//go:build !windows

// Só para desenvolver e testar fora do Windows: serviço e bandeja no mesmo processo, o hosts é um
// arquivo indicado em CODELAB_CONNECT_HOSTS e nada é instalado. A versão de verdade é a do Windows.
package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"time"
)

type platform struct{}

func hostsPath() string {
	if p := os.Getenv("CODELAB_CONNECT_HOSTS"); p != "" {
		return p
	}
	return filepath.Join(os.TempDir(), "codelab-connect-hosts")
}

func (platform) ReadHosts() (string, error) {
	data, err := os.ReadFile(hostsPath())
	if os.IsNotExist(err) {
		return "", nil
	}
	return string(data), err
}
func (platform) WriteHosts(c string) error { return os.WriteFile(hostsPath(), []byte(c), 0o644) }
func (platform) FlushDNS()                 {}
func (platform) InstallCA([]byte) error    { return nil }
func (platform) RemoveCA(string) error     { return nil }

func dataDir() string { return filepath.Join(os.TempDir(), "codelab-connect") }

const devKey = "dev"

func readControlKey() (string, error) { return devKey, nil }

// launch (desenvolvimento): sobe o "serviço" e a bandeja juntos.
func launch() error {
	go func() {
		if err := runEngine(context.Background(), devKey); err != nil {
			fmt.Fprintln(os.Stderr, "serviço:", err)
		}
	}()
	time.Sleep(300 * time.Millisecond)
	return runTray(true)
}

func runService() error              { return runEngine(context.Background(), devKey) }
func runInstall(string) error        { return errors.New("a instalação é só para Windows") }
func runUninstall() error            { return errors.New("só no Windows") }
func uninstallFromTray() error       { return errors.New("só no Windows") }
func singleInstance() (func(), bool) { return func() {}, true }
func startupEnabled() bool           { return false }
func setStartup(bool) error          { return errors.New("só no Windows") }
func writePanelFile(url string)      { fmt.Println("Painel:", url) }
func openURL(url string)             { _ = exec.Command("xdg-open", url).Start() }
func showError(err error)            { fmt.Fprintln(os.Stderr, "Erro:", err) }
func showInfo(text string)           { fmt.Println(text) }
func confirm(string) bool            { return true }
func setLabResolver(bool) error      { return nil }

func startUpdatedTray() error { return errors.New("só no Windows") }
func openPanel(url string)    { openURL(url) }
func runWindow(string) error  { return errors.New("só no Windows") }
