package remote

import (
	"context"
	"net"
	"os"
	"sync"
	"time"

	"github.com/djalmamartins/codelab/connect/internal/core"
)

// Manager liga e desliga o nó do CodeLab Connect conforme o painel, sem travar quem chama.
type Manager struct {
	Base     string // pasta dos dados do acesso remoto
	Hostname string
	AuthKey  string // só nos testes
	// OnRunning é chamado quando a conexão fica pronta, para procurar o Mac na hora.
	OnRunning func()

	run sync.Mutex // só uma troca (ligar/desligar) por vez

	mu     sync.Mutex
	want   target
	have   target
	node   *Node
	stop   context.CancelFunc
	status core.RemoteStatus
}

type target struct {
	on      bool
	control string
}

// Apply diz como deve ficar. Repetir o mesmo pedido não faz nada, a não ser tentar de novo se falhou.
func (m *Manager) Apply(enabled bool, controlURL string) {
	next := target{on: enabled}
	if enabled {
		next.control = controlURL
	}
	m.mu.Lock()
	m.want = next
	same := m.have == next
	if !same && enabled {
		m.status = core.RemoteStatus{State: core.RemoteStarting}
	}
	m.mu.Unlock()
	if !same {
		go m.reconcile()
	}
}

func (m *Manager) reconcile() {
	m.run.Lock()
	defer m.run.Unlock()
	m.mu.Lock()
	want, have := m.want, m.have
	m.mu.Unlock()
	if want == have {
		return
	}
	m.closeNode()
	if !want.on {
		return
	}
	node, err := Start(Config{Dir: StateDir(m.Base, want.control), Hostname: m.Hostname, ControlURL: want.control, AuthKey: m.AuthKey})
	m.mu.Lock()
	defer m.mu.Unlock()
	if err != nil {
		m.status = core.RemoteStatus{State: core.RemoteError, Error: err.Error()}
		return // have continua desligado: o próximo Apply tenta de novo
	}
	ctx, cancel := context.WithCancel(context.Background())
	m.node, m.stop, m.have = node, cancel, want
	m.status = core.RemoteStatus{State: core.RemoteStarting}
	go m.watch(ctx, node)
}

func (m *Manager) closeNode() {
	m.mu.Lock()
	node, stop := m.node, m.stop
	m.node, m.stop, m.have = nil, nil, target{}
	m.status = core.RemoteStatus{}
	m.mu.Unlock()
	if node != nil {
		stop()
		node.Close()
	}
}

func (m *Manager) watch(ctx context.Context, node *Node) {
	Watch(ctx, node, func(st core.RemoteStatus) {
		m.mu.Lock()
		current := m.node == node
		if current {
			m.status = st
		}
		m.mu.Unlock()
		if current && st.State == core.RemoteRunning && m.OnRunning != nil {
			m.OnRunning()
		}
	})
}

// Watch avisa a cada mudança de situação, até ctx acabar. Se a entrada na conta venceu, pede um link novo.
func Watch(ctx context.Context, node *Node, changed func(core.RemoteStatus)) {
	var last core.RemoteStatus
	starting := time.Now()
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	for {
		st := node.Status(ctx)
		if ctx.Err() != nil {
			return
		}
		if st.State != core.RemoteStarting {
			starting = time.Now()
		} else if time.Since(starting) > 20*time.Second {
			starting = time.Now()
			if node.NeedsLogin(ctx) {
				_ = node.RequestLogin(ctx)
			}
		}
		if st != last {
			last = st
			changed(st)
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

func (m *Manager) Status() core.RemoteStatus {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.status
}

// Dial conecta pela rede privada. core.ErrRemoteOff quando ela não está pronta.
func (m *Manager) Dial(ctx context.Context, network, address string) (net.Conn, error) {
	m.mu.Lock()
	node, ready := m.node, m.status.State == core.RemoteRunning
	m.mu.Unlock()
	if node == nil || !ready {
		return nil, core.ErrRemoteOff
	}
	return node.Dial(ctx, network, address)
}

// Logout tira este computador da conta e apaga a identidade guardada. O próximo Apply liga do zero.
func (m *Manager) Logout(ctx context.Context) error {
	m.run.Lock()
	defer m.run.Unlock()
	m.mu.Lock()
	node := m.node
	m.want = target{}
	m.mu.Unlock()
	if node != nil {
		_ = node.Logout(ctx) // sem internet, a identidade local some do mesmo jeito
	}
	m.closeNode()
	return os.RemoveAll(m.Base)
}
