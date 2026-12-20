//go:build windows

package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
	"unsafe"

	webview2 "github.com/jchv/go-webview2"
	"golang.org/x/sys/windows"
)

// Janela própria do CodeLab Connect: o mesmo painel, mas numa janela do Windows (WebView2, o motor
// do Edge que já vem no Windows 10 e 11), em vez de uma aba do navegador. Roda num processo à parte
// (--window) para não disputar o laço de mensagens com o ícone da bandeja.

const (
	windowTitle = "CodeLab Connect"
	windowMutex = `Local\CodeLabConnectWindow`
)

var (
	user32                  = windows.NewLazySystemDLL("user32.dll")
	procFindWindowW         = user32.NewProc("FindWindowW")
	procSetForegroundWindow = user32.NewProc("SetForegroundWindow")
	procShowWindow          = user32.NewProc("ShowWindow")
)

// openPanel abre a janela (ou traz para a frente a que já está aberta). Sem WebView2, abre no navegador.
func openPanel(url string) {
	if focusWindow() {
		return
	}
	exe, err := os.Executable()
	if err == nil {
		cmd := exec.Command(exe, "--window", url)
		if cmd.Start() == nil {
			return
		}
	}
	openURL(url)
}

func focusWindow() bool {
	title, _ := windows.UTF16PtrFromString(windowTitle)
	class, _ := windows.UTF16PtrFromString("webview")
	hwnd, _, _ := procFindWindowW.Call(uintptr(unsafe.Pointer(class)), uintptr(unsafe.Pointer(title)))
	if hwnd == 0 {
		return false
	}
	const swRestore = 9
	procShowWindow.Call(hwnd, swRestore)
	procSetForegroundWindow.Call(hwnd)
	return true
}

func runWindow(url string) error {
	if !strings.HasPrefix(url, "http://127.0.0.1:") {
		return nil
	}
	name, _ := windows.UTF16PtrFromString(windowMutex)
	handle, err := windows.CreateMutex(nil, false, name)
	if err != nil {
		if handle != 0 {
			windows.CloseHandle(handle)
		}
		focusWindow()
		return nil
	}
	defer windows.CloseHandle(handle)

	w := webview2.NewWithOptions(webview2.WebViewOptions{
		DataPath:  filepath.Join(os.Getenv("LOCALAPPDATA"), appName, "WebView2"),
		AutoFocus: true,
		WindowOptions: webview2.WindowOptions{
			Title:  windowTitle,
			Width:  620,
			Height: 760,
			IconId: 1, // o ícone do CodeLab dentro do .exe (winres)
			Center: true,
		},
	})
	if w == nil {
		// Sem o WebView2 (Windows antigo): o painel abre no navegador, como antes.
		openURL(url)
		return nil
	}
	defer w.Destroy()
	w.SetSize(480, 560, webview2.HintMin)
	w.Navigate(url)
	// Depois de uma atualização a bandeja reabre com outro endereço de painel: a janela segue o novo.
	go func() {
		current := url
		for range time.Tick(2 * time.Second) {
			data, err := os.ReadFile(panelFile())
			next := strings.TrimSpace(string(data))
			if err != nil || next == current || !strings.HasPrefix(next, "http://127.0.0.1:") {
				continue
			}
			current = next
			w.Dispatch(func() { w.Navigate(next) })
		}
	}()
	w.Run()
	return nil
}
