package main

import (
	"context"
	"fmt"
	"os"
	"strings"
	"sync"
	"time"

	"fyne.io/systray"

	"github.com/djalmamartins/codelab/connect/internal/core"
)

const maxProjectItems = 20

// runTray mostra o ícone na bandeja. Enquanto ele está aberto, o serviço mantém os nomes .lab no hosts.
func runTray(openAtStart bool) error {
	release, ok := singleInstance()
	if !ok {
		return nil // já está aberto
	}
	defer release()

	key, err := readControlKey()
	if err != nil {
		return err
	}
	backend := controlClient{key: key}
	host, _ := os.Hostname()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	panel, err := startPanel(ctx, backend, host)
	if err != nil {
		return err
	}
	writePanelFile(panel)

	var mu sync.Mutex
	var statusItem, updateItem *systray.MenuItem
	var projectItems []*systray.MenuItem
	projectURLs := make([]string, maxProjectItems)

	render := func(st core.Status, problem error) {
		mu.Lock()
		defer mu.Unlock()
		text, online := describe(st)
		if problem != nil {
			text, online = problem.Error(), false
		}
		if online {
			systray.SetIcon(iconOn)
		} else {
			systray.SetIcon(iconOff)
		}
		tip := "CodeLab Connect: " + text
		if len(tip) > 120 { // limite do Windows para a dica do ícone
			tip = tip[:120]
		}
		systray.SetTooltip(tip)
		statusItem.SetTitle(text)
		if up := st.Update; up != nil && up.Available != "" && core.NewerVersion(up.Available, Version) {
			if up.Installing {
				updateItem.SetTitle("Instalando a versão " + up.Available + "…")
				updateItem.Disable()
			} else {
				updateItem.SetTitle("Atualizar para a versão " + up.Available + "…")
				updateItem.Enable()
			}
			updateItem.Show()
			if t := "CodeLab Connect: versão " + up.Available + " disponível"; len(t) <= 120 {
				systray.SetTooltip(t)
			}
		} else {
			updateItem.Hide()
		}
		i := 0
		for _, s := range st.Servers {
			if !s.Online {
				continue
			}
			for _, p := range s.Projects {
				if i >= maxProjectItems {
					break
				}
				projectItems[i].SetTitle(p.Name + "    " + bareHost(p.URL))
				projectURLs[i] = p.URL
				projectItems[i].Show()
				i++
				for _, sub := range p.Subdomains {
					if i >= maxProjectItems {
						break
					}
					projectItems[i].SetTitle("      " + bareHost(sub))
					projectURLs[i] = sub
					projectItems[i].Show()
					i++
				}
			}
		}
		for ; i < maxProjectItems; i++ {
			projectItems[i].Hide()
			projectURLs[i] = ""
		}
	}

	// O serviço se atualizou sozinho: esta bandeja ainda é a versão antiga, então abre a nova e sai.
	var restartOnce sync.Once
	restartIfUpdated := func(st core.Status) {
		if !core.NewerVersion(st.Version, Version) {
			return
		}
		restartOnce.Do(func() {
			release()
			if err := startUpdatedTray(); err != nil {
				return
			}
			systray.Quit()
		})
	}

	// Avisa o serviço que a bandeja está aberta e atualiza o ícone.
	refresh := func() {
		err := backend.Heartbeat(true)
		st, statusErr := backend.Status()
		if err == nil {
			err = statusErr
		}
		render(st, err)
		if statusErr == nil {
			restartIfUpdated(st)
		}
	}

	onReady := func() {
		systray.SetIcon(iconOff)
		systray.SetTitle("CodeLab Connect")
		systray.SetTooltip("CodeLab Connect: procurando o CodeLab na rede…")
		systray.SetOnTapped(func() { openPanel(panel) })

		title := systray.AddMenuItem("CodeLab Connect", "")
		title.Disable()
		statusItem = systray.AddMenuItem("Procurando o CodeLab na rede…", "")
		statusItem.Disable()
		updateItem = systray.AddMenuItem("", "Baixar e instalar a versão nova do CodeLab Connect")
		updateItem.Hide()
		go func() {
			for range updateItem.ClickedCh {
				if err := backend.InstallUpdate(); err != nil {
					showError(err)
					continue
				}
				openPanel(panel) // o painel mostra o progresso
			}
		}()
		systray.AddSeparator()
		for i := 0; i < maxProjectItems; i++ {
			item := systray.AddMenuItem("", "Abrir no navegador")
			item.Hide()
			projectItems = append(projectItems, item)
			go func(i int, item *systray.MenuItem) {
				for range item.ClickedCh {
					mu.Lock()
					url := projectURLs[i]
					mu.Unlock()
					if url != "" {
						openURL(url)
					}
				}
			}(i, item)
		}
		systray.AddSeparator()
		panelItem := systray.AddMenuItem("Abrir painel…", "Parear com um Mac e ver os projetos")
		checkUpdate := systray.AddMenuItem("Procurar atualização", "Ver se há uma versão nova do CodeLab Connect")
		startup := systray.AddMenuItemCheckbox("Abrir ao entrar no Windows", "Abrir o CodeLab Connect sozinho ao entrar no Windows", startupEnabled())
		systray.AddSeparator()
		remove := systray.AddMenuItem("Desinstalar…", "Remover o app, os nomes .lab e os certificados")
		quit := systray.AddMenuItem("Sair", "Fechar e desligar os endereços .lab neste computador")

		go func() {
			for {
				select {
				case <-panelItem.ClickedCh:
					openPanel(panel)
				case <-checkUpdate.ClickedCh:
					// Rescan também procura o Mac de novo e versão nova do app.
					checkUpdate.SetTitle("Procurando atualização…")
					checkUpdate.Disable()
					_ = backend.Rescan()
					time.Sleep(5 * time.Second)
					refresh()
					checkUpdate.SetTitle("Procurar atualização")
					checkUpdate.Enable()
					st, err := backend.Status()
					switch {
					case err != nil:
						showError(err)
					case st.Update != nil && st.Update.Error != "":
						showError(fmt.Errorf("não deu para procurar atualização: %s", st.Update.Error))
					case st.Update != nil && core.NewerVersion(st.Update.Available, Version):
						if confirm("A versão " + st.Update.Available + " do CodeLab Connect está disponível (você tem a " + Version + "). Atualizar agora?") {
							if err := backend.InstallUpdate(); err != nil {
								showError(err)
							} else {
								openPanel(panel)
							}
						}
					default:
						showInfo("Você já está na versão mais recente do CodeLab Connect (" + Version + ").")
					}
				case <-startup.ClickedCh:
					want := !startup.Checked()
					if err := setStartup(want); err != nil {
						showError(err)
					} else if want {
						startup.Check()
					} else {
						startup.Uncheck()
					}
				case <-remove.ClickedCh:
					if confirm("Remover o CodeLab Connect deste computador? Os endereços .lab e os certificados do CodeLab saem junto.") {
						if err := uninstallFromTray(); err != nil {
							showError(err)
							continue
						}
						systray.Quit()
						return
					}
				case <-quit.ClickedCh:
					systray.Quit()
					return
				}
			}
		}()

		go func() {
			refresh()
			if openAtStart {
				openPanel(panel)
			}
			for {
				select {
				case <-ctx.Done():
					return
				case <-time.After(5 * time.Second):
					refresh()
				}
			}
		}()
	}
	onExit := func() {
		cancel()
		// "Só enquanto estiver acionado": ao sair, os nomes .lab saem do hosts (o pareamento fica).
		_ = backend.Heartbeat(false)
	}
	systray.Run(onReady, onExit)
	return nil
}

func describe(st core.Status) (string, bool) {
	if st.Problem != "" {
		return st.Problem, false
	}
	if !st.Paired {
		if len(st.Available) > 0 {
			return st.Available[0].Name + " encontrado. Abra o painel para parear.", false
		}
		return "Nenhum Mac pareado. Clique para abrir o painel.", false
	}
	var online []string
	for _, s := range st.Servers {
		if s.Online {
			online = append(online, s.Name)
		}
	}
	if len(online) == 0 {
		for _, s := range st.Servers {
			if s.Unpaired {
				return "Removido no Mac. Pareie de novo pelo painel.", false
			}
		}
		return "Fora da rede do CodeLab (endereços .lab desligados)", false
	}
	return fmt.Sprintf("Conectado a %s · %d endereços .lab", strings.Join(online, ", "), st.ActiveHosts), true
}

func bareHost(url string) string {
	return strings.TrimPrefix(strings.TrimPrefix(url, "https://"), "http://")
}
