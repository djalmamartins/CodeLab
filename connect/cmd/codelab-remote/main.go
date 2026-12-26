// codelab-remote é o acesso de fora da rede do CodeLab no Mac. O app abre este auxiliar quando "Acesso
// remoto" está ligado; ele entra na rede privada do Tailscale e repassa as portas do CodeLab Connect
// para o 127.0.0.1 deste Mac. Só essas portas: nada mais do Mac fica acessível.
//
// Conversa com o app por linhas: na saída, uma situação em JSON a cada mudança (core.RemoteStatus); na
// entrada, "logout" sai da conta. Quando a entrada fecha (o app saiu ou desligou), ele termina.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/djalmamartins/codelab/connect/internal/core"
	"github.com/djalmamartins/codelab/connect/internal/remote"
)

type forwards map[int]string

func (f forwards) String() string { return "" }

// Set lê "47880=47980": porta na rede privada = porta em 127.0.0.1.
func (f forwards) Set(v string) error {
	from, to, ok := strings.Cut(v, "=")
	listen, err1 := strconv.ParseUint(from, 10, 16)
	target, err2 := strconv.ParseUint(to, 10, 16)
	if !ok || err1 != nil || err2 != nil || listen == 0 || target == 0 {
		return fmt.Errorf("use porta=porta, ex.: 47880=47980")
	}
	f[int(listen)] = fmt.Sprintf("127.0.0.1:%d", target)
	return nil
}

func main() {
	ports := forwards{}
	dir := flag.String("dir", "", "pasta da identidade deste Mac na rede privada")
	name := flag.String("name", "mac", "nome deste Mac")
	control := flag.String("control-url", "", "servidor de coordenação próprio (vazio = Tailscale)")
	flag.Var(ports, "forward", "porta na rede privada = porta em 127.0.0.1 (pode repetir)")
	flag.Parse()
	if *dir == "" {
		fmt.Fprintln(os.Stderr, "falta --dir")
		os.Exit(2)
	}
	if err := run(*dir, *name, *control, ports); err != nil {
		report(core.RemoteStatus{State: core.RemoteError, Error: err.Error()})
		os.Exit(1)
	}
}

func run(base, name, control string, ports forwards) error {
	node, err := remote.Start(remote.Config{
		Dir: remote.StateDir(base, control), Hostname: remote.CleanHostname(name), ControlURL: control,
		AuthKey: os.Getenv("CODELAB_REMOTE_AUTHKEY"),
	})
	if err != nil {
		return err
	}
	defer node.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	failed := make(chan error, len(ports))
	for port, target := range ports {
		ln, err := node.Listen(port)
		if err != nil {
			return err
		}
		go func() { failed <- remote.Serve(ln, target) }()
	}
	go remote.Watch(ctx, node, report)

	closed := make(chan bool, 1)
	go func() {
		input := bufio.NewScanner(os.Stdin)
		for input.Scan() {
			if strings.TrimSpace(input.Text()) == "logout" {
				closed <- true
				return
			}
		}
		closed <- false
	}()
	select {
	case logout := <-closed:
		if !logout {
			return nil
		}
		cancel()
		lctx, done := context.WithTimeout(context.Background(), 10*time.Second)
		defer done()
		_ = node.Logout(lctx) // sem internet, a identidade local some do mesmo jeito
		node.Close()
		return os.RemoveAll(base)
	case err := <-failed:
		return err
	}
}

func report(st core.RemoteStatus) {
	data, _ := json.Marshal(st)
	os.Stdout.Write(append(data, '\n'))
}
