package core

import (
	"context"
	"errors"
	"net"
	"sync/atomic"
	"time"
)

// Situações do acesso remoto. Vazio = desligado.
const (
	RemoteStarting = "starting" // ligando
	RemoteLogin    = "login"    // falta entrar na conta (AuthURL)
	RemoteApproval = "approval" // o administrador da conta precisa aprovar este aparelho
	RemoteRunning  = "running"  // conectado
	RemoteError    = "error"
)

// RemoteStatus é a situação do acesso de fora da rede, no Mac e no Windows.
type RemoteStatus struct {
	State   string `json:"state,omitempty"`
	AuthURL string `json:"authURL,omitempty"`
	// Endereço deste computador na rede privada (100.x).
	Address string `json:"address,omitempty"`
	// Nome da rede (a conta). Precisa ser a mesma nos dois computadores.
	Network string `json:"network,omitempty"`
	Error   string `json:"error,omitempty"`
}

// RemoteInfo é o que o Mac conta do acesso remoto dele.
type RemoteInfo struct {
	Address    string `json:"address,omitempty"`
	Network    string `json:"network,omitempty"`
	ControlURL string `json:"controlURL,omitempty"`
}

// ErrRemoteOff: o acesso remoto está desligado ou ainda não conectou.
var ErrRemoteOff = errors.New("acesso remoto desligado")

// Remote é o nó do Tailscale embutido (internal/remote). Fica atrás de uma interface para o núcleo e os
// testes não dependerem dele.
type Remote interface {
	Apply(enabled bool, controlURL string)
	Status() RemoteStatus
	Dial(ctx context.Context, network, address string) (net.Conn, error)
	Logout(ctx context.Context) error
}

// DialTimeout para abrir uma conexão na rede local.
const DialTimeout = 5 * time.Second

// remoteDialTimeout: de fora, a primeira conexão ainda procura o caminho entre os roteadores.
const remoteDialTimeout = 12 * time.Second

type dialFunc func(ctx context.Context, network, address string) (net.Conn, error)

var remoteDial atomic.Pointer[dialFunc]

// UseRemote faz as conexões para endereços 100.x passarem pelo nó embutido.
func UseRemote(r Remote) {
	if r == nil {
		remoteDial.Store(nil)
		return
	}
	f := dialFunc(r.Dial)
	remoteDial.Store(&f)
}

// dial abre a conexão com o Mac. Endereços 100.x vão pelo acesso remoto embutido; com ele desligado, pelo
// Tailscale instalado no computador, se houver.
func dial(ctx context.Context, network, address string) (net.Conn, error) {
	host, _, err := net.SplitHostPort(address)
	if err != nil {
		return nil, err
	}
	if IsTailscale(host) {
		if f := remoteDial.Load(); f != nil {
			rctx, cancel := context.WithTimeout(ctx, remoteDialTimeout)
			conn, err := (*f)(rctx, network, address)
			cancel()
			if !errors.Is(err, ErrRemoteOff) {
				return conn, err
			}
		}
	}
	return (&net.Dialer{Timeout: DialTimeout}).DialContext(ctx, network, address)
}

// SetRemote liga ou desliga o acesso remoto e lembra da escolha.
func (e *Engine) SetRemote(on bool) error {
	e.mu.Lock()
	defer e.mu.Unlock()
	if err := e.load(); err != nil {
		return err
	}
	e.state.Remote = on
	if err := e.Store.Save(e.state); err != nil {
		return err
	}
	e.applyRemote()
	return nil
}

// LogoutRemote desliga e tira este computador da conta.
func (e *Engine) LogoutRemote(ctx context.Context) error {
	if err := e.SetRemote(false); err != nil {
		return err
	}
	if e.Remote == nil {
		return nil
	}
	return e.Remote.Logout(ctx)
}

// RemoteStatus é a situação agora (a do último Sync pode ter 30 s).
func (e *Engine) RemoteStatus() *RemoteStatus {
	if e.Remote == nil {
		return nil
	}
	st := e.Remote.Status()
	return &st
}

func (e *Engine) remoteReady() bool {
	return e.Remote != nil && e.Remote.Status().State == RemoteRunning
}

// applyRemote: ligado só com o app da bandeja aberto, no mesmo servidor de coordenação do Mac pareado.
func (e *Engine) applyRemote() {
	if e.Remote == nil {
		return
	}
	control := ""
	for _, s := range e.state.Servers {
		if s.Manifest != nil && s.Manifest.Remote != nil {
			control = s.Manifest.Remote.ControlURL
			break
		}
	}
	e.Remote.Apply(e.state.Remote && !e.inactive, control)
}
