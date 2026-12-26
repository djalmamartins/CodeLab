// CodeLab Connect: deixa este computador abrir os projetos .lab que o CodeLab de um Mac
// liberou na rede local. Fica na bandeja do Windows enquanto está ligado; ao sair, ou fora
// da rede do Mac, os nomes saem do arquivo hosts.
//
// Duas partes no mesmo .exe:
//   - o serviço "CodeLab Connect" (instalado uma vez, com a permissão de administrador que o
//     Windows pede): acha o Mac, atualiza o hosts e instala o certificado do HTTPS;
//   - o app da bandeja (usuário comum): ícone, menu com os projetos e o painel para parear.
package main

import (
	"context"
	_ "embed"
	"flag"
	"os"
	"path/filepath"
	"time"

	"github.com/djalmamartins/codelab/connect/internal/core"
	"github.com/djalmamartins/codelab/connect/internal/remote"
)

// Version é trocada no build (scripts/build-connect.sh).
var Version = "dev"

//go:embed assets/icon-on.ico
var iconOn []byte

//go:embed assets/icon-off.ico
var iconOff []byte

func main() {
	install := flag.Bool("install", false, "instala o serviço (precisa de administrador)")
	uninstall := flag.Bool("uninstall", false, "remove o app, os nomes do hosts e os certificados")
	service := flag.Bool("service", false, "roda como serviço do Windows")
	tray := flag.Bool("tray", false, "abre o ícone da bandeja")
	openPanel := flag.Bool("open", false, "com --tray: abre o painel ao iniciar")
	user := flag.String("user", "", "usuário do Windows que vai usar o app")
	window := flag.Bool("window", false, "abre o painel numa janela (o endereço vem depois)")
	flag.Parse()

	var err error
	switch {
	case *service:
		err = runService()
	case *install:
		err = runInstall(*user)
	case *uninstall:
		err = runUninstall()
	case *window:
		err = runWindow(flag.Arg(0))
	case *tray:
		err = runTray(*openPanel)
	default:
		err = launch()
	}
	if err != nil {
		showError(err)
		os.Exit(1)
	}
}

func newEngine() *core.Engine {
	host, _ := os.Hostname()
	node := &remote.Manager{Base: filepath.Join(dataDir(), "remote"), Hostname: remote.CleanHostname(host)}
	core.UseRemote(node)
	return &core.Engine{
		Sys:      platform{},
		Store:    core.Store{Path: filepath.Join(dataDir(), "state.json")},
		Device:   host,
		Discover: core.Discover,
		Forward:  &core.Forwarder{},
		Remote:   node,
	}
}

// loop sincroniza a cada 30 s, ou antes quando algo pede.
func loop(ctx context.Context, engine *core.Engine, wake <-chan struct{}) {
	for {
		engine.Sync(ctx)
		select {
		case <-ctx.Done():
			return
		case <-wake:
		case <-time.After(30 * time.Second):
		}
	}
}
