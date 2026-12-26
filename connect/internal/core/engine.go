package core

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"encoding/pem"
	"errors"
	"fmt"
	"net"
	"strconv"
	"strings"
	"sync"
	"time"
)

// System é o que muda de um sistema para outro: onde fica o hosts e como instalar o certificado.
type System interface {
	ReadHosts() (string, error)
	WriteHosts(content string) error
	FlushDNS()
	// InstallCA confia no certificado raiz (PEM) para HTTPS.
	InstallCA(pemData []byte) error
	// RemoveCA tira o certificado pela impressão digital SHA-1.
	RemoveCA(thumbprint string) error
}

// ServerStatus é o que a bandeja e o painel mostram de cada Mac.
type ServerStatus struct {
	Name     string          `json:"name"`
	Address  string          `json:"address"`
	Online   bool            `json:"online"`
	Unpaired bool            `json:"unpaired"`
	Problem  string          `json:"problem,omitempty"`
	Projects []SharedProject `json:"projects"`
	Hosts    []string        `json:"hosts"`
	LastSeen time.Time       `json:"lastSeen"`
	// Acesso remoto do Mac, para o painel conferir se os dois estão na mesma conta.
	Remote *RemoteInfo `json:"remote,omitempty"`
}

type Status struct {
	Servers []ServerStatus `json:"servers"`
	// CodeLabs na rede que ainda não foram pareados.
	Available []Found `json:"available"`
	// Algum Mac pareado está respondendo nesta rede.
	Online      bool      `json:"online"`
	Problem     string    `json:"problem,omitempty"`
	LastSync    time.Time `json:"lastSync"`
	Paired      bool      `json:"paired"`
	ActiveHosts int       `json:"activeHosts"`
	// O app da bandeja está aberto (os nomes só valem enquanto ele está).
	Active bool `json:"active"`
	// Versão do serviço. Se for mais nova que a da bandeja, a bandeja se reabre com o .exe novo.
	Version string `json:"version,omitempty"`
	// Última procura de versão nova feita pelo serviço, para o painel mostrar.
	Update *UpdateStatus `json:"update,omitempty"`
	// Acesso de fora da rede. nil quando esta versão não tem.
	Remote *RemoteStatus `json:"remote,omitempty"`
}

type UpdateStatus struct {
	Checked time.Time `json:"checked"`
	Latest  string    `json:"latest,omitempty"`
	Error   string    `json:"error,omitempty"`
	// Versão nova encontrada e ainda não instalada (o painel e o menu mostram "Atualizar").
	Available string `json:"available,omitempty"`
	// Instalando: etapa ("Baixando", "Instalando", "Reiniciando") e progresso do download (0 a 1).
	Installing bool    `json:"installing,omitempty"`
	Stage      string  `json:"stage,omitempty"`
	Progress   float64 `json:"progress,omitempty"`
}

// Engine mantém o arquivo hosts igual ao que os Macs pareados liberaram,
// e tira tudo quando nenhum deles responde (fora da rede).
type Engine struct {
	Sys      System
	Store    Store
	Device   string
	Discover func(ctx context.Context, wait time.Duration) ([]Found, error)
	// Ponte das 80/443 locais para as portas da rede do Mac. nil nos testes que não precisam.
	Forward *Forwarder
	// DNS local dos curingas (*.cartilha.lab). nil nos testes que não precisam.
	DNS *DNSServer
	// Acesso de fora da rede. nil nos testes que não precisam.
	Remote Remote
	// Falhas seguidas antes de tirar os nomes do hosts (evita piscar num soluço do Wi-Fi).
	GraceMisses int
	OnChange    func(Status)

	mu       sync.Mutex
	inactive bool
	state    *State
	misses   map[string]int
	lastSee  map[string]time.Time
	found    []Found

	// Trava própria: a tela lê a situação sem esperar uma procura em andamento.
	statusMu sync.Mutex
	status   Status
}

func (e *Engine) load() error {
	if e.state != nil {
		return nil
	}
	st, err := e.Store.Load()
	if err != nil {
		return err
	}
	e.state = st
	e.misses = map[string]int{}
	e.lastSee = map[string]time.Time{}
	if e.GraceMisses == 0 {
		e.GraceMisses = 2
	}
	return nil
}

func (e *Engine) Status() Status {
	e.statusMu.Lock()
	defer e.statusMu.Unlock()
	return e.status
}

func (e *Engine) setStatus(st Status) Status {
	e.statusMu.Lock()
	e.status = st
	e.statusMu.Unlock()
	if e.OnChange != nil {
		e.OnChange(st)
	}
	return st
}

// Sync procura os Macs, pede as listas e atualiza o hosts. Roda a cada 30 s e quando algo muda.
func (e *Engine) Sync(ctx context.Context) Status {
	e.mu.Lock()
	defer e.mu.Unlock()
	if err := e.load(); err != nil {
		st := e.Status()
		st.Problem = "Não deu para ler a configuração: " + err.Error()
		return e.setStatus(st)
	}
	e.applyRemote()
	if e.Discover != nil {
		if found, err := e.Discover(ctx, 3*time.Second); err == nil {
			e.found = found
		}
	}

	var entries []Entry
	var statuses []ServerStatus
	changed := false
	anyOnline := false
	var routes []Route
	domains := map[string]string{}
	for index, srv := range e.state.Servers {
		st := ServerStatus{Name: srv.Name, Address: srv.Address, Unpaired: srv.Unpaired}
		if srv.Unpaired {
			st.Problem = ErrUnpaired.Error()
			statuses = append(statuses, st)
			continue
		}
		manifest, address, err := e.fetch(ctx, srv)
		switch {
		case err == nil:
			anyOnline = true
			e.misses[srv.Name] = 0
			e.lastSee[srv.Name] = time.Now()
			if srv.Address != address {
				srv.Address = address
				changed = true
			}
			srv.Manifest = &manifest
			changed = true
			if msg := e.ensureCA(srv, manifest.CertificateAuthority); msg != "" {
				st.Problem = msg
			}
		case errors.Is(err, ErrUnpaired):
			srv.Unpaired = true
			srv.Manifest = nil
			changed = true
			st.Unpaired = true
			st.Problem = err.Error()
		default:
			e.misses[srv.Name]++
			st.Problem = "O Mac não respondeu nesta rede."
			if e.remoteReady() {
				st.Problem = "O Mac não respondeu, nem na rede local nem pelo acesso remoto. Ele está ligado, com o CodeLab aberto?"
			}
		}
		st.Address = srv.Address
		if srv.Manifest != nil {
			st.Remote = srv.Manifest.Remote
		}
		st.LastSeen = e.lastSee[srv.Name]
		st.Online = err == nil
		// Nomes ficam enquanto o Mac responde, ou por poucas tentativas depois que ele some.
		if srv.Manifest != nil && !srv.Unpaired && e.misses[srv.Name] < e.GraceMisses {
			m := srv.Manifest
			ep := MacEndpoint(m, srv.Address)
			macIP := ep.Address
			target := macIP
			if ep.HTTPPort > 0 && ep.HTTPSPort > 0 {
				// Ponte local: nomes → 127.77.0.N; 127.77.0.N:80/443 → Mac:47880/47843.
				local := LoopbackFor(index)
				target = local
				routes = append(routes,
					Route{Listen: net.JoinHostPort(local, strconv.Itoa(orDefault(m.HTTPPort, 80))), Target: net.JoinHostPort(macIP, strconv.Itoa(ep.HTTPPort)), Server: srv.Name},
					Route{Listen: net.JoinHostPort(local, strconv.Itoa(orDefault(m.HTTPSPort, 443))), Target: net.JoinHostPort(macIP, strconv.Itoa(ep.HTTPSPort)), Server: srv.Name},
				)
			}
			for _, h := range m.Hosts {
				entries = append(entries, Entry{Address: target, Host: h, Server: srv.Name})
				if ValidHost(strings.ToLower(h)) {
					domains[strings.ToLower(h)] = target
				}
			}
			st.Projects = m.Projects
			st.Hosts = m.Hosts
		}
		statuses = append(statuses, st)
	}
	if changed {
		_ = e.Store.Save(e.state)
	}

	problem := ""
	if e.inactive {
		// App da bandeja fechado: nomes fora do hosts, pareamento guardado.
		entries = nil
		routes = nil
		domains = nil
	}
	if e.DNS != nil {
		e.DNS.Set(domains)
	}
	if e.Forward != nil {
		for listen, err := range e.Forward.Apply(routes) {
			_, port, _ := net.SplitHostPort(listen)
			problem = fmt.Sprintf("A porta %s deste computador está em uso por outro programa (IIS, XAMPP, Skype…). Feche-o para os endereços .lab abrirem. (%v)", port, err)
		}
	}
	if err := e.applyHosts(entries); err != nil {
		problem = "Não deu para atualizar o arquivo hosts: " + err.Error()
	}
	return e.setStatus(Status{
		Servers:     statuses,
		Available:   e.unpairedFound(),
		Online:      anyOnline,
		Problem:     problem,
		LastSync:    time.Now(),
		Paired:      len(e.state.Servers) > 0,
		ActiveHosts: countValid(entries),
		Active:      !e.inactive,
	})
}

func countValid(entries []Entry) int {
	seen := map[string]bool{}
	for _, en := range entries {
		if ValidHost(strings.ToLower(en.Host)) && ValidIPv4(en.Address) {
			seen[strings.ToLower(en.Host)] = true
		}
	}
	return len(seen)
}

// candidates: onde tentar achar o Mac, na ordem: Bonjour agora, último IP, nome .local.
func (e *Engine) candidates(ctx context.Context, srv *Server) []string {
	var list []string
	add := func(a string) {
		if ValidIPv4(a) && !contains(list, a) {
			list = append(list, a)
		}
	}
	for _, f := range e.found {
		if f.Name == srv.Name {
			for _, a := range f.Addresses {
				add(a)
			}
			if f.HostName != "" {
				srv.HostName = f.HostName
			}
		}
	}
	seenHere := len(list) > 0
	if !seenHere && e.remoteReady() && srv.Manifest != nil {
		// Fora da rede do Mac: começa pelo acesso remoto. O IP da rede local pode ser de outro aparelho aqui.
		for _, ep := range srv.Manifest.Endpoints {
			if IsTailscale(ep.Address) {
				add(ep.Address)
			}
		}
	}
	add(srv.Address)
	// Os outros endereços que o Mac mandou na última lista: fora de casa, o do Tailscale (100.x);
	// de volta em casa, o da rede local.
	if srv.Manifest != nil {
		for _, ep := range srv.Manifest.Endpoints {
			add(ep.Address)
		}
	}
	if srv.HostName != "" {
		lctx, cancel := context.WithTimeout(ctx, 2*time.Second)
		defer cancel()
		if addrs, err := net.DefaultResolver.LookupHost(lctx, srv.HostName); err == nil {
			for _, a := range addrs {
				add(a)
			}
		}
	}
	return list
}

func (e *Engine) fetch(ctx context.Context, srv *Server) (Manifest, string, error) {
	var lastErr error = errors.New("sem endereço")
	for _, address := range e.candidates(ctx, srv) {
		m, err := FetchManifest(address, srv.Port, srv.Token)
		if err == nil {
			return m, address, nil
		}
		if errors.Is(err, ErrUnpaired) {
			return Manifest{}, address, err
		}
		lastErr = err
	}
	return Manifest{}, "", lastErr
}

// ensureCA instala o certificado raiz do Mac uma vez (e de novo se ele mudar).
func (e *Engine) ensureCA(srv *Server, pemText string) string {
	if strings.TrimSpace(pemText) == "" {
		return ""
	}
	thumb, err := Thumbprint([]byte(pemText))
	if err != nil {
		return "O certificado do HTTPS veio inválido."
	}
	if contains(srv.Certificates, thumb) {
		return ""
	}
	if err := e.Sys.InstallCA([]byte(pemText)); err != nil {
		return "Não deu para instalar o certificado do HTTPS: " + err.Error()
	}
	srv.Certificates = append(srv.Certificates, thumb)
	return ""
}

// Thumbprint é o SHA-1 do certificado em maiúsculas, como o Windows mostra.
func Thumbprint(pemData []byte) (string, error) {
	block, _ := pem.Decode(pemData)
	if block == nil || block.Type != "CERTIFICATE" {
		return "", errors.New("não é um certificado PEM")
	}
	sum := sha1.Sum(block.Bytes)
	return strings.ToUpper(hex.EncodeToString(sum[:])), nil
}

func (e *Engine) applyHosts(entries []Entry) error {
	current, err := e.Sys.ReadHosts()
	if err != nil {
		return err
	}
	block := RenderBlock(entries)
	if CurrentBlock(current) == CurrentBlock(block) {
		return nil
	}
	if err := e.Sys.WriteHosts(ReplaceBlock(current, block)); err != nil {
		return err
	}
	e.Sys.FlushDNS()
	return nil
}

func (e *Engine) unpairedFound() []Found {
	var out []Found
	for _, f := range e.found {
		paired := false
		for _, s := range e.state.Servers {
			if s.Name == f.Name && !s.Unpaired {
				paired = true
			}
		}
		if !paired {
			out = append(out, f)
		}
	}
	return out
}

// Pair digita o código num Mac. address pode ser um IP digitado à mão.
func (e *Engine) Pair(ctx context.Context, address string, port int, code string) error {
	address = strings.TrimSpace(address)
	if port == 0 {
		port = 47801
	}
	if !ValidIPv4(address) {
		return fmt.Errorf("%q não é um IP da rede local nem do Tailscale (ex.: 192.168.0.15 ou 100.101.5.7)", address)
	}
	code = strings.ReplaceAll(strings.TrimSpace(code), " ", "")
	name, err := Hello(address, port)
	if err != nil {
		return fmt.Errorf("não achei o CodeLab em %s:%d. O Mac está ligado, com o compartilhamento ativo? (%v)", address, port, err)
	}
	token, manifest, err := Pair(address, port, code, e.Device)
	if err != nil {
		return err
	}
	e.mu.Lock()
	if err := e.load(); err != nil {
		e.mu.Unlock()
		return err
	}
	var hostName string
	for _, f := range e.found {
		if f.Name == name {
			hostName = f.HostName
		}
	}
	// Pareou de novo com o mesmo Mac: troca o antigo.
	var kept []*Server
	var certs []string
	for _, s := range e.state.Servers {
		if s.Name == name {
			certs = s.Certificates
			continue
		}
		kept = append(kept, s)
	}
	e.state.Servers = append(kept, &Server{
		Name: name, HostName: hostName, Address: address, Port: port, Token: token,
		PairedAt: time.Now(), Certificates: certs, Manifest: &manifest,
	})
	e.misses[name] = 0
	err = e.Store.Save(e.state)
	e.mu.Unlock()
	if err != nil {
		return err
	}
	e.Sync(ctx)
	return nil
}

// Remove esquece um Mac: tira os nomes dele do hosts e o certificado (se nenhum outro usa).
func (e *Engine) Remove(ctx context.Context, name string) error {
	e.mu.Lock()
	if err := e.load(); err != nil {
		e.mu.Unlock()
		return err
	}
	var kept []*Server
	var removed *Server
	for _, s := range e.state.Servers {
		if s.Name == name {
			removed = s
			continue
		}
		kept = append(kept, s)
	}
	e.state.Servers = kept
	if removed != nil {
		for _, thumb := range removed.Certificates {
			if !e.certInUse(thumb) {
				_ = e.Sys.RemoveCA(thumb)
			}
		}
	}
	err := e.Store.Save(e.state)
	e.mu.Unlock()
	e.Sync(ctx)
	return err
}

// Uninstall tira o bloco do hosts e os certificados instalados. Usado ao desinstalar.
func (e *Engine) Uninstall() error {
	e.mu.Lock()
	defer e.mu.Unlock()
	if err := e.load(); err != nil {
		return err
	}
	for _, s := range e.state.Servers {
		for _, thumb := range s.Certificates {
			_ = e.Sys.RemoveCA(thumb)
		}
	}
	e.state.Servers = nil
	_ = e.Store.Save(e.state)
	if e.Forward != nil {
		e.Forward.Close()
	}
	return e.applyHosts(nil)
}

func (e *Engine) certInUse(thumb string) bool {
	for _, s := range e.state.Servers {
		if contains(s.Certificates, thumb) {
			return true
		}
	}
	return false
}

// SetActive liga ou desliga os nomes no hosts sem esquecer os Macs. Desligado quando o app da
// bandeja está fechado ("só funciona enquanto estiver acionado"). Devolve true se mudou.
func (e *Engine) SetActive(active bool) bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.inactive == !active {
		return false
	}
	e.inactive = !active
	if !active {
		_ = e.applyHosts(nil)
		if e.Forward != nil {
			e.Forward.Close()
		}
		if e.DNS != nil {
			e.DNS.Set(nil)
		}
	}
	if e.load() == nil {
		e.applyRemote()
	}
	return true
}

// Active diz se os nomes estão ligados.
func (e *Engine) Active() bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return !e.inactive
}

func orDefault(v, d int) int {
	if v == 0 {
		return d
	}
	return v
}

// MacEndpoint escolhe o IP do Mac e as portas para onde repassar: o IP que respondeu a este
// computador, se o Mac publicou nele; senão o principal.
func MacEndpoint(m *Manifest, reached string) Endpoint {
	for _, e := range m.Endpoints {
		if e.Address == reached && ValidIPv4(e.Address) {
			return e
		}
	}
	for _, e := range m.Endpoints {
		if ValidIPv4(e.Address) {
			return e
		}
	}
	return Endpoint{Address: MacTarget(m, reached), HTTPPort: m.LANHTTPPort, HTTPSPort: m.LANHTTPSPort}
}

// MacTarget escolhe o IP do Mac para onde repassar. Um Mac com cabo e Wi-Fi tem dois IPs; o que
// respondeu a este computador é o que certamente funciona, se o Mac disser que publicou nele.
func MacTarget(m *Manifest, reached string) string {
	for _, a := range m.Addresses {
		if a == reached && ValidIPv4(a) {
			return a
		}
	}
	if ValidIPv4(m.Address) {
		return m.Address
	}
	return reached
}
