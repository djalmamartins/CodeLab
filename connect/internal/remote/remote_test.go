package remote

import (
	"context"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/djalmamartins/codelab/connect/internal/core"
	"tailscale.com/net/netns"
	"tailscale.com/tstest/integration"
	"tailscale.com/tstest/integration/testcontrol"
	"tailscale.com/types/logger"
)

// Servidor de coordenação do próprio Tailscale, para testes: tudo neste computador, sem conta.
func startControl(t *testing.T, requireLogin bool) (*testcontrol.Server, string) {
	t.Helper()
	netns.SetEnabled(false)
	t.Cleanup(func() { netns.SetEnabled(true) })
	control := &testcontrol.Server{
		DERPMap:     integration.RunDERPAndSTUN(t, logger.Discard, "127.0.0.1"),
		RequireAuth: requireLogin,
		Logf:        logger.Discard,
	}
	control.HTTPTestServer = httptest.NewUnstartedServer(control)
	control.HTTPTestServer.Start()
	t.Cleanup(control.HTTPTestServer.Close)
	return control, control.HTTPTestServer.URL
}

func waitFor(t *testing.T, what string, status func() core.RemoteStatus, want string) core.RemoteStatus {
	t.Helper()
	deadline := time.Now().Add(40 * time.Second)
	var st core.RemoteStatus
	for time.Now().Before(deadline) {
		if st = status(); st.State == want {
			return st
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Fatalf("%s: queria %q, ficou em %+v", what, want, st)
	return st
}

type memSys struct{ hosts string }

func (m *memSys) ReadHosts() (string, error) { return m.hosts, nil }
func (m *memSys) WriteHosts(c string) error  { m.hosts = c; return nil }
func (m *memSys) FlushDNS()                  {}
func (m *memSys) InstallCA([]byte) error     { return nil }
func (m *memSys) RemoveCA(string) error      { return nil }

// O caminho inteiro, com duas pontas de verdade: o Mac (nó + repasse das portas) e o Windows (Engine +
// Manager) só se enxergam pela rede privada. Pareia pelo 100.x, abre o site e tudo some ao desligar.
func TestWindowsReachesMacOnlyThroughRemote(t *testing.T) {
	control, url := startControl(t, true)

	// O "Mac": a resposta do CodeLab e o Apache, os dois só em 127.0.0.1.
	var macAddress string
	mac := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		manifest := core.Manifest{Server: "CodeLab em Mac", HTTPPort: 18080, HTTPSPort: 18443, Hosts: []string{"loja.lab"},
			Endpoints: []core.Endpoint{{Address: "10.255.255.1", HTTPPort: 47880, HTTPSPort: 47843}, {Address: macAddress, HTTPPort: 47880, HTTPSPort: 47843}},
			Projects:  []core.SharedProject{{Name: "loja", URL: "http://loja.lab"}},
			Remote:    &core.RemoteInfo{Address: macAddress, ControlURL: url}}
		switch r.URL.Path {
		case "/v1/hello":
			json.NewEncoder(w).Encode(map[string]any{"app": "CodeLab", "server": "CodeLab em Mac"})
		case "/v1/pair":
			json.NewEncoder(w).Encode(map[string]any{"token": "t", "manifest": manifest})
		case "/v1/manifest":
			json.NewEncoder(w).Encode(manifest)
		}
	}))
	defer mac.Close()
	apache := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.Copy(io.Discard, r.Body)
		io.WriteString(w, "site de "+r.Host+strings.Repeat(".", 300_000))
	}))
	defer apache.Close()

	node, err := Start(Config{Dir: t.TempDir(), Hostname: "codelab-mac", ControlURL: url})
	if err != nil {
		t.Fatal(err)
	}
	defer node.Close()
	for port, target := range map[int]string{47801: mac.Listener.Addr().String(), 47880: apache.Listener.Addr().String()} {
		ln, err := node.Listen(port)
		if err != nil {
			t.Fatal(err)
		}
		go Serve(ln, target)
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	macStatus := func() core.RemoteStatus { return node.Status(ctx) }
	login := waitFor(t, "Mac", macStatus, core.RemoteLogin)
	if !control.CompleteAuth(login.AuthURL) {
		t.Fatalf("link de entrada desconhecido: %s", login.AuthURL)
	}
	macAddress = waitFor(t, "Mac", macStatus, core.RemoteRunning).Address
	if !core.IsTailscale(macAddress) {
		t.Fatalf("endereço do Mac: %q", macAddress)
	}

	// O "Windows".
	ready := make(chan struct{}, 8)
	manager := &Manager{Base: t.TempDir(), Hostname: "codelab-pc", OnRunning: func() { ready <- struct{}{} }}
	core.UseRemote(manager)
	defer core.UseRemote(nil)
	// Pareado em casa ontem; agora está em outra rede, onde o IP local do Mac não responde.
	store := core.Store{Path: filepath.Join(t.TempDir(), "s.json")}
	if err := store.Save(&core.State{Servers: []*core.Server{{Name: "CodeLab em Mac", Address: "10.255.255.1", Port: 47801, Token: "t",
		Manifest: &core.Manifest{Endpoints: []core.Endpoint{{Address: "10.255.255.1", HTTPPort: 47880, HTTPSPort: 47843}, {Address: macAddress, HTTPPort: 47880, HTTPSPort: 47843}},
			Remote: &core.RemoteInfo{Address: macAddress, ControlURL: url}}}}}); err != nil {
		t.Fatal(err)
	}
	sys := &memSys{}
	engine := &core.Engine{Sys: sys, Device: "PC", Remote: manager, Forward: &core.Forwarder{}, Store: store}
	defer engine.Forward.Close()
	defer manager.closeNode()
	if st := engine.RemoteStatus(); st.State != "" {
		t.Fatalf("começa desligado: %+v", st)
	}
	if err := engine.SetRemote(true); err != nil {
		t.Fatal(err)
	}
	login = waitFor(t, "Windows", manager.Status, core.RemoteLogin)
	if !control.CompleteAuth(login.AuthURL) {
		t.Fatalf("link de entrada desconhecido: %s", login.AuthURL)
	}
	waitFor(t, "Windows", manager.Status, core.RemoteRunning)
	select {
	case <-ready:
	case <-time.After(5 * time.Second):
		t.Fatal("OnRunning não foi chamado")
	}

	st := engine.Sync(ctx)
	if !st.Online || len(st.Servers) != 1 || st.Servers[0].Address != macAddress || !strings.Contains(sys.hosts, "loja.lab") {
		t.Fatalf("não achou o Mac pelo acesso remoto: %+v\nhosts: %s", st, sys.hosts)
	}
	get := func() (string, error) {
		client := &http.Client{Timeout: 20 * time.Second, Transport: &http.Transport{DisableKeepAlives: true}}
		req, _ := http.NewRequest(http.MethodPost, "http://127.77.0.1:18080/", strings.NewReader(strings.Repeat("x", 300_000)))
		req.Host = "loja.lab"
		resp, err := client.Do(req)
		if err != nil {
			return "", err
		}
		defer resp.Body.Close()
		body, err := io.ReadAll(resp.Body)
		return string(body), err
	}
	body, err := get()
	if err != nil || !strings.HasPrefix(body, "site de loja.lab") || len(body) < 300_000 {
		t.Fatalf("site: %d bytes, %v", len(body), err)
	}
	// Parear pelo endereço 100.x também funciona.
	if err := engine.Pair(ctx, macAddress, 0, "123 456"); err != nil {
		t.Fatalf("parear de fora: %v", err)
	}
	// Só as portas abertas de propósito respondem.
	dctx, stop := context.WithTimeout(ctx, 5*time.Second)
	defer stop()
	if conn, err := manager.Dial(dctx, "tcp", net.JoinHostPort(macAddress, "3306")); err == nil {
		conn.Close()
		t.Fatal("a porta do banco não deveria abrir")
	}

	// Bandeja fechada: a conexão cai junto com os nomes. Aberta de novo: volta sem pedir para entrar.
	engine.SetActive(false)
	waitFor(t, "bandeja fechada", manager.Status, "")
	if _, err := manager.Dial(ctx, "tcp", net.JoinHostPort(macAddress, "47801")); err != core.ErrRemoteOff {
		t.Fatalf("desligado deveria recusar: %v", err)
	}
	engine.SetActive(true)
	waitFor(t, "bandeja aberta", manager.Status, core.RemoteRunning)

	// Sair da conta apaga a identidade: a próxima vez pede para entrar.
	if err := engine.LogoutRemote(ctx); err != nil {
		t.Fatal(err)
	}
	if err := engine.SetRemote(true); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "depois de sair", manager.Status, core.RemoteLogin)
}

func TestNames(t *testing.T) {
	for raw, want := range map[string]string{"Mac mini de Djalma": "codelab-mac-mini-de-djalma", "MSRV-DESING": "codelab-msrv-desing", "ação!": "codelab-a-o", "": "codelab"} {
		if got := CleanHostname(raw); got != want {
			t.Errorf("%q: %q, queria %q", raw, got, want)
		}
	}
	for _, ok := range []string{"", "https://hs.exemplo.com", "http://10.0.0.5:8080"} {
		if !ValidControlURL(ok) {
			t.Errorf("%q deveria valer", ok)
		}
	}
	for _, bad := range []string{"hs.exemplo.com", "ftp://x", "https://", "https://u:p@x", "javascript:alert(1)"} {
		if ValidControlURL(bad) {
			t.Errorf("%q não deveria valer", bad)
		}
	}
	if StateDir("/x", "") == StateDir("/x", "https://a") || StateDir("/x", "https://a") == StateDir("/x", "https://b") {
		t.Error("cada servidor precisa da própria pasta")
	}
}
