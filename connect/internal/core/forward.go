package core

import (
	"context"
	"fmt"
	"io"
	"net"
	"sync"
)

// O Mac publica o Apache em portas altas (47880/47843) porque o Docker Desktop já ocupa as 80/443
// dele. Aqui, cada Mac pareado ganha um endereço de loopback próprio (127.77.0.1, .2…): os nomes
// .lab apontam para ele no hosts, e o Forwarder escuta nas 80/443 desse endereço e repassa a conexão
// inteira (TLS incluído, sem abrir) para o Mac. Para o navegador é como se o site estivesse aqui.

// Route liga um endereço local a um endereço do Mac.
type Route struct {
	Listen string // ex.: 127.77.0.1:443
	Target string // ex.: 10.0.0.10:47843
	Server string
}

// LoopbackFor dá o endereço local do i-ésimo Mac pareado.
func LoopbackFor(index int) string {
	return fmt.Sprintf("127.77.%d.%d", (index+1)/250, (index+1)%250)
}

// IsCodeLabLoopback: 127.77.x.x, os endereços que o app usa.
func IsCodeLabLoopback(address string) bool {
	ip := net.ParseIP(address).To4()
	return ip != nil && ip[0] == 127 && ip[1] == 77
}

type Forwarder struct {
	mu        sync.Mutex
	listeners map[string]*forward
}

type forward struct {
	listener net.Listener
	mu       sync.Mutex
	target   string
}

func (f *forward) currentTarget() string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.target
}

// Apply deixa abertas exatamente estas rotas. Devolve os erros por endereço (ex.: porta ocupada).
func (fw *Forwarder) Apply(routes []Route) map[string]error {
	fw.mu.Lock()
	defer fw.mu.Unlock()
	if fw.listeners == nil {
		fw.listeners = map[string]*forward{}
	}
	want := map[string]string{}
	for _, r := range routes {
		want[r.Listen] = r.Target
	}
	for listen, f := range fw.listeners {
		if _, keep := want[listen]; !keep {
			f.listener.Close()
			delete(fw.listeners, listen)
		}
	}
	errs := map[string]error{}
	for listen, target := range want {
		if f, ok := fw.listeners[listen]; ok {
			f.mu.Lock()
			f.target = target
			f.mu.Unlock()
			continue
		}
		ln, err := net.Listen("tcp", listen)
		if err != nil {
			errs[listen] = err
			continue
		}
		f := &forward{listener: ln, target: target}
		fw.listeners[listen] = f
		go f.serve()
	}
	return errs
}

// Close fecha tudo (app desligado, fora da rede, desinstalação).
func (fw *Forwarder) Close() { fw.Apply(nil) }

func (f *forward) serve() {
	for {
		conn, err := f.listener.Accept()
		if err != nil {
			return // fechado
		}
		go f.pipe(conn)
	}
}

func (f *forward) pipe(client net.Conn) {
	defer client.Close()
	server, err := dial(context.Background(), "tcp", f.currentTarget())
	if err != nil {
		return
	}
	defer server.Close()
	Pipe(client, server)
}

// Pipe copia nos dois sentidos até os dois lados terminarem. Quando um lado para de mandar, o outro é
// avisado (meia-conexão), seja uma conexão comum ou uma do acesso remoto.
func Pipe(a, b net.Conn) {
	done := make(chan struct{}, 2)
	one := func(to, from net.Conn) {
		io.Copy(to, from)
		if half, ok := to.(interface{ CloseWrite() error }); ok {
			half.CloseWrite()
		} else {
			to.Close()
		}
		done <- struct{}{}
	}
	go one(b, a)
	go one(a, b)
	<-done
	<-done
}
