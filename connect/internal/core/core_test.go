package core

import (
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/json"
	"encoding/pem"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestReplaceBlockKeepsTheRestOfTheFile(t *testing.T) {
	original := "# Copyright (c) Microsoft\r\n127.0.0.1 localhost\r\n10.0.0.9 intranet.local\r\n"
	block := RenderBlock([]Entry{
		{Address: "192.168.0.15", Host: "cartilha.lab", Server: "CodeLab em Mac mini"},
		{Address: "192.168.0.15", Host: "status.cartilha.lab", Server: "CodeLab em Mac mini"},
		{Address: "192.168.0.15", Host: "cartilha.lab", Server: "CodeLab em Mac mini"}, // repetido
		{Address: "192.168.0.15", Host: "google.com", Server: "x"},                     // não é .lab
		{Address: "8.8.8.8", Host: "x.lab", Server: "x"},                               // fora da rede local
	})
	updated := ReplaceBlock(original, block)
	if !strings.HasPrefix(updated, original) {
		t.Fatalf("o começo do arquivo mudou:\n%q", updated)
	}
	if !strings.Contains(updated, "192.168.0.15\tstatus.cartilha.lab\r\n") {
		t.Fatalf("faltou o nome ou o CRLF:\n%q", updated)
	}
	if strings.Contains(updated, "google.com") || strings.Contains(updated, "8.8.8.8") {
		t.Fatalf("aceitou nome ou IP proibido:\n%q", updated)
	}
	if strings.Count(updated, "\tcartilha.lab\r\n") != 1 {
		t.Fatalf("nome repetido:\n%q", updated)
	}
	// De novo com outro bloco: troca, não duplica.
	again := ReplaceBlock(updated, RenderBlock([]Entry{{Address: "192.168.0.20", Host: "cbc.lab", Server: "s"}}))
	if strings.Count(again, BlockBegin) != 1 || strings.Contains(again, "cartilha") || !strings.Contains(again, "cbc.lab") {
		t.Fatalf("troca do bloco falhou:\n%q", again)
	}
	// Sem nada: volta ao original.
	if back := ReplaceBlock(again, ""); back != original {
		t.Fatalf("remoção não devolveu o original:\n%q\n%q", back, original)
	}
}

func TestValidation(t *testing.T) {
	for _, h := range []string{"cartilha.lab", "status.cartilha.lab", "a-b.lab", "x_y.lab"} {
		if !ValidHost(h) {
			t.Errorf("%s deveria valer", h)
		}
	}
	for _, h := range []string{"lab", "google.com", "-x.lab", "a..lab", "a b.lab", "*.x.lab", "evil.lab\n1.2.3.4 bank.com"} {
		if ValidHost(h) {
			t.Errorf("%q não deveria valer", h)
		}
	}
	for _, ip := range []string{"192.168.0.15", "10.0.0.1", "172.16.5.4", "100.101.5.7"} {
		if !ValidIPv4(ip) {
			t.Errorf("%s deveria valer", ip)
		}
	}
	for _, ip := range []string{"8.8.8.8", "127.0.0.1", "172.32.0.1", "192.168.0", "192.168.0.256", "a.b.c.d", "100.128.0.1", "100.63.1.1"} {
		if ValidIPv4(ip) {
			t.Errorf("%s não deveria valer", ip)
		}
	}
}

func TestUnescapeInstance(t *testing.T) {
	if got := UnescapeInstance(`CodeLab\ em\ Mac\032mini`); got != "CodeLab em Mac mini" {
		t.Fatal(got)
	}
}

// Sistema de mentira: guarda o hosts e os certificados em memória.
type fakeSys struct {
	hosts   string
	cas     []string
	flushes int
}

func (f *fakeSys) ReadHosts() (string, error) { return f.hosts, nil }
func (f *fakeSys) WriteHosts(c string) error  { f.hosts = c; return nil }
func (f *fakeSys) FlushDNS()                  { f.flushes++ }
func (f *fakeSys) InstallCA(p []byte) error {
	t, _ := Thumbprint(p)
	f.cas = append(f.cas, t)
	return nil
}
func (f *fakeSys) RemoveCA(thumb string) error {
	var kept []string
	for _, c := range f.cas {
		if c != thumb {
			kept = append(kept, c)
		}
	}
	f.cas = kept
	return nil
}

func testCA(t *testing.T) string {
	key, _ := rsa.GenerateKey(rand.Reader, 2048)
	tpl := &x509.Certificate{SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "mkcert teste"},
		NotBefore: time.Now(), NotAfter: time.Now().Add(time.Hour), IsCA: true, BasicConstraintsValid: true}
	der, err := x509.CreateCertificate(rand.Reader, tpl, tpl, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}))
}

// Um CodeLab de mentira, com o mesmo protocolo do app do Mac.
func fakeCodeLab(t *testing.T, manifest *Manifest, code string) (*httptest.Server, *bool) {
	token := "tok-123"
	revoked := false
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/v1/hello":
			json.NewEncoder(w).Encode(map[string]any{"app": "CodeLab", "server": "CodeLab em Mac mini", "version": 1})
		case "/v1/pair":
			var body map[string]string
			json.NewDecoder(r.Body).Decode(&body)
			if body["code"] != code {
				w.WriteHeader(403)
				json.NewEncoder(w).Encode(map[string]string{"error": "Código errado."})
				return
			}
			json.NewEncoder(w).Encode(map[string]any{"token": token, "manifest": manifest})
		case "/v1/manifest":
			if revoked || r.Header.Get("Authorization") != "Bearer "+token {
				w.WriteHeader(401)
				json.NewEncoder(w).Encode(map[string]string{"error": "não pareado"})
				return
			}
			json.NewEncoder(w).Encode(manifest)
		}
	}))
	return srv, &revoked
}

func TestPairSyncLeaveNetworkAndUnpair(t *testing.T) {
	ca := testCA(t)
	manifest := &Manifest{Server: "CodeLab em Mac mini", Address: "192.168.0.15", HTTPPort: 80, HTTPSPort: 443,
		Hosts: []string{"cartilha.lab", "status.cartilha.lab"}, CertificateAuthority: ca}
	server, revoked := fakeCodeLab(t, manifest, "123456")
	host, portText, _ := net.SplitHostPort(strings.TrimPrefix(server.URL, "http://"))
	port, _ := strconv.Atoi(portText)

	sys := &fakeSys{hosts: "127.0.0.1 localhost\n"}
	engine := &Engine{Sys: sys, Store: Store{Path: filepath.Join(t.TempDir(), "state.json")}, Device: "PC"}
	// httptest escuta em 127.0.0.1, que não é IP de rede local: o teste deixa passar.
	allowLoopbackForTests = true
	defer func() { allowLoopbackForTests = false }()

	ctx := context.Background()
	if err := engine.Pair(ctx, host, port, "000000"); err == nil || !strings.Contains(err.Error(), "Código errado") {
		t.Fatalf("código errado deveria falhar: %v", err)
	}
	if err := engine.Pair(ctx, host, port, "123 456"); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(sys.hosts, "192.168.0.15\tstatus.cartilha.lab") || sys.flushes != 1 {
		t.Fatalf("hosts não atualizado:\n%s", sys.hosts)
	}
	if len(sys.cas) != 1 {
		t.Fatalf("certificado não instalado: %v", sys.cas)
	}
	st := engine.Status()
	if !st.Online || st.ActiveHosts != 2 || len(st.Servers) != 1 {
		t.Fatalf("status errado: %+v", st)
	}

	// App da bandeja fechado: nomes saem; aberto de novo: voltam.
	engine.SetActive(false)
	if strings.Contains(sys.hosts, "cartilha.lab") {
		t.Fatal("desligado deveria tirar os nomes")
	}
	engine.Sync(ctx)
	if strings.Contains(sys.hosts, "cartilha.lab") || engine.Status().Active {
		t.Fatal("sync desligado não pode pôr os nomes")
	}
	engine.SetActive(true)
	engine.Sync(ctx)
	if !strings.Contains(sys.hosts, "cartilha.lab") {
		t.Fatal("ligado de novo deveria pôr os nomes")
	}
	sys.flushes = 1

	// Sync de novo sem mudança: não reescreve nem reinstala.
	engine.Sync(ctx)
	if sys.flushes != 1 || len(sys.cas) != 1 {
		t.Fatalf("reescreveu à toa: flush=%d cas=%v", sys.flushes, sys.cas)
	}

	// Fora da rede: o Mac some. Na 1ª falha os nomes ficam; na 2ª saem.
	server.Close()
	engine.Sync(ctx)
	if !strings.Contains(sys.hosts, "cartilha.lab") {
		t.Fatal("tirou os nomes na primeira falha")
	}
	st = engine.Sync(ctx)
	if strings.Contains(sys.hosts, "cartilha.lab") || st.Online {
		t.Fatalf("deveria ter tirado os nomes fora da rede:\n%s", sys.hosts)
	}
	if sys.hosts != "127.0.0.1 localhost\n" {
		t.Fatalf("hosts não voltou ao original: %q", sys.hosts)
	}

	// Removido no Mac (401): marca e não volta a pôr nomes.
	server2, revoked2 := fakeCodeLab(t, manifest, "123456")
	defer server2.Close()
	_ = revoked
	_, p2, _ := net.SplitHostPort(strings.TrimPrefix(server2.URL, "http://"))
	engine.state.Servers[0].Port, _ = strconv.Atoi(p2)
	st = engine.Sync(ctx)
	if !st.Online || !strings.Contains(sys.hosts, "cartilha.lab") {
		t.Fatalf("deveria ter voltado ao achar o Mac de novo: %+v", st)
	}
	*revoked2 = true
	st = engine.Sync(ctx)
	if !st.Servers[0].Unpaired || strings.Contains(sys.hosts, "cartilha.lab") {
		t.Fatalf("deveria marcar como removido e tirar os nomes: %+v\n%s", st, sys.hosts)
	}

	// Esquecer o Mac tira o certificado.
	if err := engine.Remove(ctx, "CodeLab em Mac mini"); err != nil {
		t.Fatal(err)
	}
	if len(sys.cas) != 0 || len(engine.Status().Servers) != 0 {
		t.Fatalf("remoção incompleta: cas=%v", sys.cas)
	}
}

func TestForwarderBridgesToTheMac(t *testing.T) {
	// "Mac": responde com o que recebe, prefixado.
	mac, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer mac.Close()
	go func() {
		for {
			c, err := mac.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				buf := make([]byte, 64)
				n, _ := c.Read(buf)
				c.Write(append([]byte("mac:"), buf[:n]...))
			}(c)
		}
	}()

	fw := &Forwarder{}
	listen := "127.77.0.1:18443"
	if errs := fw.Apply([]Route{{Listen: listen, Target: mac.Addr().String()}}); len(errs) > 0 {
		t.Fatal(errs)
	}
	conn, err := net.Dial("tcp", listen)
	if err != nil {
		t.Fatal(err)
	}
	conn.Write([]byte("oi"))
	buf := make([]byte, 64)
	n, _ := conn.Read(buf)
	conn.Close()
	if string(buf[:n]) != "mac:oi" {
		t.Fatalf("ponte devolveu %q", buf[:n])
	}
	// Porta ocupada vira erro, não pânico.
	other := &Forwarder{}
	if errs := other.Apply([]Route{{Listen: listen, Target: "x:1"}}); errs[listen] == nil {
		t.Fatal("deveria acusar porta em uso")
	}
	fw.Close()
	if _, err := net.DialTimeout("tcp", listen, time.Second); err == nil {
		t.Fatal("deveria ter fechado")
	}
}

func TestEngineUsesLoopbackBridgeWhenMacSendsLANPorts(t *testing.T) {
	manifest := &Manifest{Server: "Mac", HTTPPort: 18080, HTTPSPort: 18443, LANHTTPPort: 47880, LANHTTPSPort: 47843,
		Hosts: []string{"cartilha.lab"}}
	server, _ := fakeCodeLab(t, manifest, "111111")
	defer server.Close()
	host, portText, _ := net.SplitHostPort(strings.TrimPrefix(server.URL, "http://"))
	port, _ := strconv.Atoi(portText)
	allowLoopbackForTests = true
	defer func() { allowLoopbackForTests = false }()

	sys := &fakeSys{}
	fw := &Forwarder{}
	defer fw.Close()
	engine := &Engine{Sys: sys, Store: Store{Path: filepath.Join(t.TempDir(), "s.json")}, Device: "PC", Forward: fw}
	if err := engine.Pair(context.Background(), host, port, "111111"); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(sys.hosts, "127.77.0.1\tcartilha.lab") {
		t.Fatalf("hosts deveria apontar para a ponte:\n%s", sys.hosts)
	}
	fw.mu.Lock()
	got := map[string]string{}
	for l, f := range fw.listeners {
		got[l] = f.currentTarget()
	}
	fw.mu.Unlock()
	if got["127.77.0.1:18443"] != "127.0.0.1:47843" || got["127.77.0.1:18080"] != "127.0.0.1:47880" {
		t.Fatalf("rotas erradas: %v", got)
	}
	// Bandeja fechada: ponte fecha.
	engine.SetActive(false)
	if _, err := net.DialTimeout("tcp", "127.77.0.1:18443", time.Second); err == nil {
		t.Fatal("ponte deveria fechar com o app desligado")
	}
}

func TestDNSAnswersWildcards(t *testing.T) {
	d := &DNSServer{}
	d.Set(map[string]string{"cartilha.lab": "127.77.0.1", "talk.connect.lab": "127.77.0.2"})
	if err := d.Start("127.0.0.1:0"); err != nil {
		t.Fatal(err)
	}
	defer d.Close()
	addr := d.conn.LocalAddr().String()
	r := &net.Resolver{PreferGo: true, Dial: func(ctx context.Context, _, _ string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, "udp", addr)
	}}
	ctx := context.Background()
	for name, want := range map[string]string{"status.cartilha.lab": "127.77.0.1", "cartilha.lab": "127.77.0.1", "a.b.cartilha.lab": "127.77.0.1", "talk.connect.lab": "127.77.0.2"} {
		ips, err := r.LookupIP(ctx, "ip4", name)
		if err != nil || len(ips) != 1 || ips[0].String() != want {
			t.Errorf("%s → %v %v", name, ips, err)
		}
	}
	if _, err := r.LookupIP(ctx, "ip4", "connect.lab"); err == nil {
		t.Error("connect.lab não foi liberado e deveria dar NXDOMAIN")
	}
}

func TestMacTargetPrefersReachedAddress(t *testing.T) {
	m := &Manifest{Address: "10.0.0.10", Addresses: []string{"10.0.0.10", "10.0.0.34"}}
	if got := MacTarget(m, "10.0.0.34"); got != "10.0.0.34" {
		t.Fatalf("got %s", got)
	}
	if got := MacTarget(m, "10.0.0.99"); got != "10.0.0.10" {
		t.Fatalf("got %s", got)
	}
	if got := MacTarget(&Manifest{Address: "10.0.0.10"}, "10.0.0.34"); got != "10.0.0.10" {
		t.Fatalf("versão antiga do Mac: got %s", got)
	}
	if got := MacTarget(&Manifest{}, "10.0.0.34"); got != "10.0.0.34" {
		t.Fatalf("got %s", got)
	}
}

func TestMacEndpointUsesPortsOfReachedAddress(t *testing.T) {
	m := &Manifest{Address: "10.0.0.10", LANHTTPPort: 47880, LANHTTPSPort: 47843, Addresses: []string{"10.0.0.10"},
		Endpoints: []Endpoint{{"10.0.0.10", 47880, 47843}, {"10.0.0.34", 47881, 47844}}}
	if got := MacEndpoint(m, "10.0.0.34"); got != (Endpoint{"10.0.0.34", 47881, 47844}) {
		t.Fatalf("got %+v", got)
	}
	if got := MacEndpoint(m, "10.0.0.99"); got != (Endpoint{"10.0.0.10", 47880, 47843}) {
		t.Fatalf("got %+v", got)
	}
	old := &Manifest{Address: "10.0.0.10", LANHTTPPort: 47880, LANHTTPSPort: 47843}
	if got := MacEndpoint(old, "10.0.0.34"); got != (Endpoint{"10.0.0.10", 47880, 47843}) {
		t.Fatalf("Mac antigo: got %+v", got)
	}
}

func TestTailscaleAddress(t *testing.T) {
	if !IsTailscale("100.101.5.7") || IsTailscale("10.0.0.10") || IsTailscale("100.128.0.1") {
		t.Error("IsTailscale errado")
	}
}

// Fora de casa o Mac não responde no IP da rede local: o Windows tenta os outros endereços da última lista (Tailscale).
func TestCandidatesIncludeManifestEndpoints(t *testing.T) {
	engine := &Engine{Store: Store{Path: filepath.Join(t.TempDir(), "s.json")}, Device: "PC"}
	srv := &Server{Name: "Mac", Address: "10.0.0.10", Manifest: &Manifest{Endpoints: []Endpoint{
		{Address: "10.0.0.10", HTTPPort: 47880, HTTPSPort: 47843},
		{Address: "100.101.5.7", HTTPPort: 47880, HTTPSPort: 47843},
		{Address: "8.8.8.8", HTTPPort: 1, HTTPSPort: 2},
	}}}
	got := engine.candidates(context.Background(), srv)
	if len(got) != 2 || got[0] != "10.0.0.10" || got[1] != "100.101.5.7" {
		t.Fatalf("candidatos: %v", got)
	}
}
