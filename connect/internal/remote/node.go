// Package remote é o acesso de fora da rede: um nó do Tailscale dentro do próprio programa (tsnet).
// Não precisa instalar o Tailscale no computador nem abrir portas no roteador. O mesmo código roda no
// auxiliar do CodeLab no Mac (cmd/codelab-remote) e no serviço do CodeLab Connect no Windows.
package remote

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"strings"

	"github.com/djalmamartins/codelab/connect/internal/core"
	"tailscale.com/envknob"
	"tailscale.com/ipn"
	"tailscale.com/tsnet"
)

func init() {
	// O tsnet manda os registros de funcionamento para log.tailscale.com por padrão. Aqui não.
	envknob.SetNoLogsNoSupport()
}

// Config de um nó.
type Config struct {
	// Dir guarda a identidade do nó (chaves). Só o dono pode ler.
	Dir string
	// Hostname é o nome do aparelho na conta Tailscale.
	Hostname string
	// ControlURL é o servidor que coordena as conexões. Vazio = Tailscale; ou o endereço de um Headscale.
	ControlURL string
	// AuthKey entra sem abrir o navegador (opcional).
	AuthKey string
}

// Node é este computador dentro da rede privada.
type Node struct {
	server *tsnet.Server
}

// ValidControlURL aceita vazio (Tailscale) ou http(s)://servidor.
func ValidControlURL(raw string) bool {
	if raw == "" {
		return true
	}
	u, err := url.Parse(raw)
	return err == nil && (u.Scheme == "https" || u.Scheme == "http") && u.Hostname() != "" && u.User == nil
}

// StateDir separa a identidade por servidor de coordenação: trocar de servidor não mistura as contas.
func StateDir(base, controlURL string) string {
	if controlURL == "" {
		return filepath.Join(base, "tailscale")
	}
	sum := sha256.Sum256([]byte(controlURL))
	return filepath.Join(base, "servidor-"+hex.EncodeToString(sum[:6]))
}

// CleanHostname deixa só o que cabe num nome de aparelho: "Mac mini de Djalma" → "codelab-mac-mini-de-djalma".
func CleanHostname(raw string) string {
	var b strings.Builder
	dash := false
	for _, r := range strings.ToLower(raw) {
		if (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') {
			if dash && b.Len() > 0 {
				b.WriteByte('-')
			}
			dash = false
			b.WriteRune(r)
		} else {
			dash = true
		}
	}
	name := "codelab-" + b.String()
	if len(name) > 63 {
		name = name[:63]
	}
	return strings.TrimRight(name, "-")
}

// Start liga o nó. Volta logo; o andamento (falta entrar na conta, conectado…) vem de Status.
func Start(cfg Config) (*Node, error) {
	if !ValidControlURL(cfg.ControlURL) {
		return nil, fmt.Errorf("%q não é um endereço de servidor (ex.: https://headscale.exemplo.com)", cfg.ControlURL)
	}
	if err := os.MkdirAll(cfg.Dir, 0o700); err != nil {
		return nil, err
	}
	control := cfg.ControlURL
	if control == "" {
		control = ipn.DefaultControlURL
	}
	s := &tsnet.Server{
		Dir:        cfg.Dir,
		Hostname:   cfg.Hostname,
		ControlURL: control,
		AuthKey:    cfg.AuthKey,
		UserLogf:   func(string, ...any) {}, // o link de entrada vai pelo Status, não pelo log
	}
	if err := s.Start(); err != nil {
		s.Close()
		return nil, err
	}
	return &Node{server: s}, nil
}

// Status lê a situação atual.
func (n *Node) Status(ctx context.Context) core.RemoteStatus {
	lc, err := n.server.LocalClient()
	if err != nil {
		return core.RemoteStatus{State: core.RemoteError, Error: err.Error()}
	}
	st, err := lc.StatusWithoutPeers(ctx)
	if err != nil {
		return core.RemoteStatus{State: core.RemoteError, Error: err.Error()}
	}
	out := core.RemoteStatus{State: core.RemoteStarting}
	switch st.BackendState {
	case ipn.Running.String():
		out.State = core.RemoteRunning
	case ipn.NeedsLogin.String():
		// Sem o link ainda, segue "ligando": a tela só pede para entrar quando dá para clicar.
		if st.AuthURL != "" {
			out.State = core.RemoteLogin
			out.AuthURL = st.AuthURL
		}
	case ipn.NeedsMachineAuth.String():
		out.State = core.RemoteApproval
	}
	for _, ip := range st.TailscaleIPs {
		if ip.Is4() && out.State == core.RemoteRunning {
			out.Address = ip.String()
		}
	}
	if st.CurrentTailnet != nil {
		out.Network = st.CurrentTailnet.Name
	}
	return out
}

// NeedsLogin: o servidor quer que alguém entre na conta (com ou sem link já emitido).
func (n *Node) NeedsLogin(ctx context.Context) bool {
	lc, err := n.server.LocalClient()
	if err != nil {
		return false
	}
	st, err := lc.StatusWithoutPeers(ctx)
	return err == nil && st.BackendState == ipn.NeedsLogin.String()
}

// RequestLogin pede um link novo de entrada (a chave do aparelho venceu, por exemplo).
func (n *Node) RequestLogin(ctx context.Context) error {
	lc, err := n.server.LocalClient()
	if err != nil {
		return err
	}
	return lc.StartLoginInteractive(ctx)
}

// Logout tira este computador da conta.
func (n *Node) Logout(ctx context.Context) error {
	lc, err := n.server.LocalClient()
	if err != nil {
		return err
	}
	return lc.Logout(ctx)
}

func (n *Node) Dial(ctx context.Context, network, address string) (net.Conn, error) {
	return n.server.Dial(ctx, network, address)
}

// Listen escuta numa porta só na rede privada: nada abre na rede local nem na internet.
func (n *Node) Listen(port int) (net.Listener, error) {
	return n.server.Listen("tcp", fmt.Sprintf(":%d", port))
}

func (n *Node) Close() error { return n.server.Close() }

// Serve repassa cada conexão que chega em ln para target, até ln fechar.
func Serve(ln net.Listener, target string) error {
	for {
		conn, err := ln.Accept()
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return nil
			}
			return err
		}
		go func() {
			defer conn.Close()
			upstream, err := net.DialTimeout("tcp", target, core.DialTimeout)
			if err != nil {
				return
			}
			defer upstream.Close()
			core.Pipe(conn, upstream)
		}()
	}
}
