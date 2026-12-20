//go:build windows

package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"

	"github.com/djalmamartins/codelab/connect/internal/core"
	"golang.org/x/sys/windows/registry"
	"golang.org/x/sys/windows/svc"
	"golang.org/x/sys/windows/svc/mgr"
)

const (
	appName      = "CodeLab Connect"
	exeName      = "CodeLabConnect.exe"
	serviceName  = "CodeLabConnect"
	runValue     = "CodeLab Connect"
	firewallRule = "CodeLab Connect (descoberta na rede)"
	uninstallKy  = `Software\Microsoft\Windows\CurrentVersion\Uninstall\CodeLabConnect`
	runKey       = `Software\Microsoft\Windows\CurrentVersion\Run`
)

func installDir() string   { return filepath.Join(os.Getenv("ProgramFiles"), appName) }
func installedExe() string { return filepath.Join(installDir(), exeName) }
func dataDir() string      { return filepath.Join(os.Getenv("ProgramData"), appName) }

// Endereço do painel, para uma segunda abertura do app (sem administrador) conseguir mostrá-lo.
func panelFile() string { return filepath.Join(os.Getenv("LOCALAPPDATA"), appName, "panel.url") }

// MARK: - Hosts e certificado

type platform struct{}

func hostsPath() string {
	return filepath.Join(os.Getenv("SystemRoot"), "System32", "drivers", "etc", "hosts")
}

func (platform) ReadHosts() (string, error) {
	data, err := os.ReadFile(hostsPath())
	if os.IsNotExist(err) {
		return "", nil
	}
	return string(data), err
}

func (platform) WriteHosts(content string) error {
	path := hostsPath()
	// Cópia do original na primeira vez, por garantia.
	backup := path + ".codelab-backup"
	if _, err := os.Stat(backup); os.IsNotExist(err) {
		if data, err := os.ReadFile(path); err == nil {
			_ = os.WriteFile(backup, data, 0o644)
		}
	}
	// Escreve no próprio arquivo (sem trocar por outro) para manter as permissões do Windows.
	err := os.WriteFile(path, []byte(content), 0o644)
	if err != nil && errors.Is(err, os.ErrPermission) {
		// Hosts marcado como somente leitura.
		_ = os.Chmod(path, 0o644)
		err = os.WriteFile(path, []byte(content), 0o644)
	}
	return err
}

func (platform) FlushDNS() { _ = hidden("ipconfig", "/flushdns").Run() }

func (platform) InstallCA(pemData []byte) error {
	file, err := os.CreateTemp("", "codelab-ca-*.pem")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	if _, err := file.Write(pemData); err != nil {
		file.Close()
		return err
	}
	file.Close()
	out, err := hidden("certutil", "-addstore", "-f", "Root", file.Name()).CombinedOutput()
	if err != nil {
		return fmt.Errorf("%v: %s", err, strings.TrimSpace(string(out)))
	}
	return nil
}

func (platform) RemoveCA(thumbprint string) error {
	return hidden("certutil", "-delstore", "Root", thumbprint).Run()
}

// setLabResolver liga (ou tira) a regra do Windows que manda só as consultas .lab para o DNS local
// do app (NRPT). Assim status.cartilha.lab funciona sem estar no hosts; o resto da internet não muda.
func setLabResolver(on bool) error {
	script := "Get-DnsClientNrptRule | Where-Object { $_.Comment -eq 'CodeLab Connect' } | Remove-DnsClientNrptRule -Force"
	if on {
		host := strings.Split(core.DNSAddress, ":")[0]
		script += "; Add-DnsClientNrptRule -Namespace '.lab' -NameServers '" + host + "' -Comment 'CodeLab Connect'"
	}
	out, err := hidden("powershell", "-NoProfile", "-NonInteractive", "-Command", script).CombinedOutput()
	_ = hidden("ipconfig", "/flushdns").Run()
	if err != nil {
		return fmt.Errorf("%v: %s", err, strings.TrimSpace(string(out)))
	}
	return nil
}

// hidden roda um comando do Windows sem piscar janela preta.
func hidden(name string, args ...string) *exec.Cmd {
	cmd := exec.Command(name, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000} // CREATE_NO_WINDOW
	return cmd
}

// MARK: - Administrador (só para instalar e desinstalar, com o aviso normal do Windows)

func isAdmin() bool { return windows.GetCurrentProcessToken().IsElevated() }

// elevate abre o próprio app como administrador (o Windows mostra o aviso) e espera terminar.
func elevate(args string) error {
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	code, err := shellExecuteAndWait("runas", exe, args)
	if errors.Is(err, windows.ERROR_CANCELLED) {
		return errors.New("é preciso permitir no aviso do Windows: o CodeLab Connect instala um serviço que atualiza o arquivo hosts e o certificado do HTTPS")
	}
	if err != nil {
		return err
	}
	if code != 0 {
		return errSilent
	}
	return nil
}

// errSilent: o processo de administrador já mostrou o erro.
var errSilent = errors.New("")

type shellExecuteInfo struct {
	cbSize       uint32
	fMask        uint32
	hwnd         uintptr
	lpVerb       *uint16
	lpFile       *uint16
	lpParameters *uint16
	lpDirectory  *uint16
	nShow        int32
	hInstApp     uintptr
	lpIDList     uintptr
	lpClass      *uint16
	hkeyClass    uintptr
	dwHotKey     uint32
	hIcon        uintptr
	hProcess     windows.Handle
}

var procShellExecuteEx = windows.NewLazySystemDLL("shell32.dll").NewProc("ShellExecuteExW")

func shellExecuteAndWait(verb, file, args string) (uint32, error) {
	info := shellExecuteInfo{
		fMask:        0x00000040, // SEE_MASK_NOCLOSEPROCESS
		lpVerb:       windows.StringToUTF16Ptr(verb),
		lpFile:       windows.StringToUTF16Ptr(file),
		lpParameters: windows.StringToUTF16Ptr(args),
		nShow:        windows.SW_HIDE,
	}
	info.cbSize = uint32(unsafe.Sizeof(info))
	ok, _, callErr := procShellExecuteEx.Call(uintptr(unsafe.Pointer(&info)))
	if ok == 0 {
		return 0, callErr
	}
	defer windows.CloseHandle(info.hProcess)
	if _, err := windows.WaitForSingleObject(info.hProcess, windows.INFINITE); err != nil {
		return 0, err
	}
	var code uint32
	if err := windows.GetExitCodeProcess(info.hProcess, &code); err != nil {
		return 0, err
	}
	return code, nil
}

// MARK: - Abrir pelo ícone (duplo clique)

// launch: na primeira vez (ou numa versão nova) instala o serviço, com o aviso do Windows;
// depois só abre a bandeja e o painel, como usuário comum.
func launch() error {
	exe, _ := os.Executable()
	running := strings.EqualFold(filepath.Clean(exe), filepath.Clean(installedExe()))
	if !serviceInstalled() || !fileExists(installedExe()) || (!running && !sameFile(exe, installedExe())) {
		first := !serviceInstalled()
		if first && !confirm("Instalar o CodeLab Connect neste computador?\n\n"+
			"Ele abre os projetos que o CodeLab do Mac liberou na rede local (endereços .lab), só dentro da sua rede "+
			"e só enquanto o ícone estiver na bandeja.\n\n"+
			"Vai para Arquivos de Programas, com atalhos na Área de Trabalho e no menu Iniciar. "+
			"O Windows pede a permissão de administrador uma vez.") {
			return nil
		}
		if err := elevate("--install --user " + syscall.EscapeArg(currentUser())); err != nil {
			return err
		}
		if first {
			_ = setStartup(true)
		}
	}
	if trayRunning() {
		return openPanelWhenReady(10 * time.Second)
	}
	cmd := exec.Command(installedExe(), "--tray", "--open")
	return cmd.Start()
}

func openPanelWhenReady(wait time.Duration) error {
	deadline := time.Now().Add(wait)
	for time.Now().Before(deadline) {
		if data, err := os.ReadFile(panelFile()); err == nil {
			url := strings.TrimSpace(string(data))
			if resp, err := http.Get(url + "api/state"); err == nil {
				io.Copy(io.Discard, resp.Body)
				resp.Body.Close()
				openPanel(url)
				return nil
			}
		}
		time.Sleep(500 * time.Millisecond)
	}
	showInfo("O CodeLab Connect está aberto. Clique no ícone dele na bandeja do Windows, perto do relógio.")
	return nil
}

func writePanelFile(url string) {
	_ = os.MkdirAll(filepath.Dir(panelFile()), 0o755)
	_ = os.WriteFile(panelFile(), []byte(url), 0o600)
}

func removePanelFile() { _ = os.Remove(panelFile()) }

// MARK: - Instalação (como administrador)

func runInstall(who string) error {
	if !isAdmin() {
		return elevate("--install --user " + syscall.EscapeArg(currentUser()))
	}
	if who == "" {
		who = currentUser()
	}
	m, err := mgr.Connect()
	if err != nil {
		return fmt.Errorf("não deu para falar com os serviços do Windows: %v", err)
	}
	defer m.Disconnect()

	existing, err := m.OpenService(serviceName)
	if err == nil {
		stopService(existing)
	}

	if err := os.MkdirAll(installDir(), 0o755); err != nil {
		return err
	}
	exe, _ := os.Executable()
	if !strings.EqualFold(filepath.Clean(exe), filepath.Clean(installedExe())) {
		stopOtherInstances() // bandejas da versão anterior
		if err := copyFile(exe, installedExe()); err != nil {
			if existing != nil {
				existing.Close()
			}
			return fmt.Errorf("não deu para copiar o app para %s: %v", installDir(), err)
		}
	}

	if err := prepareDataDir(who); err != nil {
		return err
	}

	config := mgr.Config{
		DisplayName:  appName,
		Description:  "Aponta os endereços .lab liberados no CodeLab do Mac para ele, enquanto o CodeLab Connect está aberto na bandeja.",
		StartType:    mgr.StartAutomatic,
		ErrorControl: mgr.ErrorNormal,
	}
	var service *mgr.Service
	if existing != nil {
		service = existing
		current, err := service.Config()
		if err == nil {
			current.DisplayName, current.Description, current.StartType = config.DisplayName, config.Description, config.StartType
			current.BinaryPathName = syscall.EscapeArg(installedExe()) + " --service"
			_ = service.UpdateConfig(current)
		}
	} else {
		service, err = m.CreateService(serviceName, installedExe(), config, "--service")
		if err != nil {
			return fmt.Errorf("não deu para criar o serviço: %v", err)
		}
	}
	defer service.Close()
	_ = service.SetRecoveryActions([]mgr.RecoveryAction{
		{Type: mgr.ServiceRestart, Delay: 5 * time.Second},
		{Type: mgr.ServiceRestart, Delay: 30 * time.Second},
	}, 86400)
	if err := service.Start(); err != nil {
		return fmt.Errorf("o serviço foi instalado, mas não iniciou: %v", err)
	}

	// Deixa o Windows Firewall aceitar as respostas da descoberta (Bonjour/mDNS) em redes privadas.
	_ = hidden("netsh", "advfirewall", "firewall", "delete", "rule", "name="+firewallRule).Run()
	_ = hidden("netsh", "advfirewall", "firewall", "add", "rule", "name="+firewallRule, "dir=in", "action=allow",
		"program="+installedExe(), "protocol=UDP", "localport=5353", "profile=private,domain").Run()

	registerUninstall()
	createShortcuts()
	return nil
}

// MARK: - Atalhos (Área de Trabalho e menu Iniciar, para todos os usuários)

func shortcutPaths() []string {
	return []string{
		filepath.Join(os.Getenv("PUBLIC"), "Desktop", appName+".lnk"),
		filepath.Join(os.Getenv("ProgramData"), `Microsoft\Windows\Start Menu\Programs`, appName+".lnk"),
	}
}

// createShortcuts usa o WScript.Shell do próprio Windows (via PowerShell) para criar os .lnk.
func createShortcuts() {
	quote := func(v string) string { return "'" + strings.ReplaceAll(v, "'", "''") + "'" }
	var script strings.Builder
	script.WriteString("$s = New-Object -ComObject WScript.Shell; ")
	for _, link := range shortcutPaths() {
		script.WriteString(fmt.Sprintf("$l = $s.CreateShortcut(%s); $l.TargetPath = %s; $l.WorkingDirectory = %s; "+
			"$l.IconLocation = %s; $l.Description = %s; $l.Save(); ",
			quote(link), quote(installedExe()), quote(installDir()), quote(installedExe()+",0"),
			quote("Abrir os projetos .lab do CodeLab do Mac")))
	}
	_ = hidden("powershell", "-NoProfile", "-NonInteractive", "-Command", script.String()).Run()
	_ = os.WriteFile(shortcutsMarker(), []byte(Version), 0o644)
}

func shortcutsMarker() string { return filepath.Join(dataDir(), "shortcuts-created") }

func removeShortcuts() {
	for _, link := range shortcutPaths() {
		_ = os.Remove(link)
	}
}

// prepareDataDir: pasta só do sistema e dos administradores (guarda os acessos aos Macs);
// a chave de controle também pode ser lida pelo usuário que instalou, para a bandeja dele funcionar.
func prepareDataDir(who string) error {
	if err := os.MkdirAll(dataDir(), 0o755); err != nil {
		return err
	}
	if err := setACL(dataDir(), "D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)"); err != nil {
		return fmt.Errorf("não deu para proteger %s: %v", dataDir(), err)
	}
	keyFile := controlKeyFile()
	if !fileExists(keyFile) {
		buf := make([]byte, 32)
		if _, err := rand.Read(buf); err != nil {
			return err
		}
		if err := os.WriteFile(keyFile, []byte(hex.EncodeToString(buf)), 0o600); err != nil {
			return err
		}
	}
	sid, _, _, err := windows.LookupSID("", who)
	if err != nil {
		return fmt.Errorf("usuário %s não encontrado: %v", who, err)
	}
	return setACL(keyFile, "D:P(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;"+sid.String()+")")
}

func setACL(path, sddl string) error {
	sd, err := windows.SecurityDescriptorFromString(sddl)
	if err != nil {
		return err
	}
	dacl, _, err := sd.DACL()
	if err != nil {
		return err
	}
	return windows.SetNamedSecurityInfo(path, windows.SE_FILE_OBJECT,
		windows.DACL_SECURITY_INFORMATION|windows.PROTECTED_DACL_SECURITY_INFORMATION, nil, nil, dacl, nil)
}

func controlKeyFile() string { return filepath.Join(dataDir(), "control.key") }

func readControlKey() (string, error) {
	data, err := os.ReadFile(controlKeyFile())
	if err != nil {
		return "", errors.New("o CodeLab Connect não está instalado para este usuário. Abra o instalador de novo")
	}
	return strings.TrimSpace(string(data)), nil
}

func serviceInstalled() bool {
	m, err := mgr.Connect()
	if err != nil {
		// Usuário comum não consegue abrir o gerenciador com todos os direitos; tenta só leitura.
		h, err := windows.OpenSCManager(nil, nil, windows.SC_MANAGER_CONNECT)
		if err != nil {
			return false
		}
		defer windows.CloseServiceHandle(h)
		name, _ := windows.UTF16PtrFromString(serviceName)
		s, err := windows.OpenService(h, name, windows.SERVICE_QUERY_STATUS)
		if err != nil {
			return false
		}
		windows.CloseServiceHandle(s)
		return true
	}
	defer m.Disconnect()
	s, err := m.OpenService(serviceName)
	if err != nil {
		return false
	}
	s.Close()
	return true
}

func stopService(s *mgr.Service) {
	status, err := s.Control(svc.Stop)
	if err != nil {
		return
	}
	for i := 0; i < 50 && status.State != svc.Stopped; i++ {
		time.Sleep(200 * time.Millisecond)
		if status, err = s.Query(); err != nil {
			return
		}
	}
}

func registerUninstall() {
	key, _, err := registry.CreateKey(registry.LOCAL_MACHINE, uninstallKy, registry.SET_VALUE)
	if err != nil {
		return
	}
	defer key.Close()
	exe := installedExe()
	_ = key.SetStringValue("DisplayName", appName)
	_ = key.SetStringValue("DisplayVersion", Version)
	_ = key.SetStringValue("Publisher", "CodeLab")
	_ = key.SetStringValue("DisplayIcon", exe)
	_ = key.SetStringValue("InstallLocation", installDir())
	_ = key.SetStringValue("UninstallString", `"`+exe+`" --uninstall`)
	_ = key.SetDWordValue("NoModify", 1)
	_ = key.SetDWordValue("NoRepair", 1)
}

// MARK: - Serviço

type windowsService struct{}

func (windowsService) Execute(_ []string, requests <-chan svc.ChangeRequest, status chan<- svc.Status) (bool, uint32) {
	status <- svc.Status{State: svc.StartPending}
	key, err := readControlKey()
	if err != nil {
		return false, 1
	}
	afterUpdate()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- runEngine(ctx, key) }()
	updated := make(chan struct{})
	go autoUpdate(ctx, updated)
	status <- svc.Status{State: svc.Running, Accepts: svc.AcceptStop | svc.AcceptShutdown}
	for {
		select {
		case <-updated:
			// O .exe novo já está no lugar. Sair sem avisar "parado" faz o Windows reiniciar o
			// serviço em 5 s (ações de recuperação), agora com a versão nova.
			status <- svc.Status{State: svc.StopPending}
			cancel()
			<-done
			os.Exit(3)
		case req := <-requests:
			switch req.Cmd {
			case svc.Interrogate:
				status <- req.CurrentStatus
			case svc.Stop, svc.Shutdown:
				status <- svc.Status{State: svc.StopPending}
				cancel()
				<-done
				return false, 0
			}
		case err := <-done:
			cancel()
			if err != nil {
				return false, 1
			}
			return false, 0
		}
	}
}

func runService() error {
	isService, err := svc.IsWindowsService()
	if err != nil || !isService {
		return errors.New("esta opção é usada pelo Windows para rodar o serviço")
	}
	return svc.Run(serviceName, windowsService{})
}

// MARK: - Desinstalar

func runUninstall() error {
	if !isAdmin() {
		if err := elevate("--uninstall"); err != nil {
			return err
		}
		removeUserParts()
		showInfo("O CodeLab Connect foi removido. Os endereços .lab e os certificados que ele colocou saíram deste computador.")
		return nil
	}
	if m, err := mgr.Connect(); err == nil {
		if s, err := m.OpenService(serviceName); err == nil {
			stopService(s)
			_ = s.Delete()
			s.Close()
		}
		m.Disconnect()
	}
	_ = newEngine().Uninstall() // tira o bloco do hosts e os certificados
	_ = setLabResolver(false)
	stopOtherInstances()
	_ = hidden("netsh", "advfirewall", "firewall", "delete", "rule", "name="+firewallRule).Run()
	_ = registry.DeleteKey(registry.LOCAL_MACHINE, uninstallKy)
	removeShortcuts()
	_ = os.RemoveAll(dataDir())
	removeUserParts()
	// O .exe em uso não pode ser apagado agora: apaga a pasta alguns segundos depois.
	return hidden("cmd", "/C", `ping -n 4 127.0.0.1 >nul & rmdir /S /Q "`+installDir()+`"`).Start()
}

func uninstallFromTray() error {
	if err := elevate("--uninstall"); err != nil {
		return err
	}
	removeUserParts()
	return nil
}

// Partes do usuário: abrir ao entrar no Windows e o endereço do painel.
func removeUserParts() {
	if key, err := registry.OpenKey(registry.CURRENT_USER, runKey, registry.SET_VALUE); err == nil {
		_ = key.DeleteValue(runValue)
		key.Close()
	}
	removePanelFile()
}

func stopOtherInstances() {
	_ = hidden("taskkill", "/F", "/FI", "IMAGENAME eq "+exeName, "/FI", "PID ne "+strconv.Itoa(os.Getpid())).Run()
}

// MARK: - Abrir ao entrar no Windows (do usuário, sem administrador)

func startupEnabled() bool {
	key, err := registry.OpenKey(registry.CURRENT_USER, runKey, registry.QUERY_VALUE)
	if err != nil {
		return false
	}
	defer key.Close()
	_, _, err = key.GetStringValue(runValue)
	return err == nil
}

func setStartup(enabled bool) error {
	key, _, err := registry.CreateKey(registry.CURRENT_USER, runKey, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer key.Close()
	if !enabled {
		return key.DeleteValue(runValue)
	}
	return key.SetStringValue(runValue, syscall.EscapeArg(installedExe())+" --tray")
}

// MARK: - Uma bandeja por sessão, janelas e navegador

const trayMutex = `Local\CodeLabConnectTray`

func singleInstance() (func(), bool) {
	name, _ := windows.UTF16PtrFromString(trayMutex)
	handle, err := windows.CreateMutex(nil, false, name)
	if err != nil {
		if handle != 0 {
			windows.CloseHandle(handle)
		}
		return func() {}, false
	}
	return func() {
		removePanelFile()
		windows.CloseHandle(handle)
	}, true
}

func trayRunning() bool {
	name, _ := windows.UTF16PtrFromString(trayMutex)
	handle, err := windows.CreateMutex(nil, false, name)
	if handle != 0 {
		windows.CloseHandle(handle)
	}
	return errors.Is(err, windows.ERROR_ALREADY_EXISTS)
}

func openURL(url string) {
	_ = hidden("rundll32", "url.dll,FileProtocolHandler", url).Start()
}

const (
	mbOK           = 0x0
	mbYesNo        = 0x4
	mbIconError    = 0x10
	mbIconQuestion = 0x20
	mbIconInfo     = 0x40
	idYes          = 6
)

func box(text string, flags uint32) int32 {
	t, _ := windows.UTF16PtrFromString(text)
	c, _ := windows.UTF16PtrFromString(appName)
	ret, _ := windows.MessageBox(0, t, c, flags)
	return ret
}

func showError(err error) {
	if err == nil || err == errSilent || err.Error() == "" {
		return
	}
	box("Não deu certo: "+err.Error(), mbOK|mbIconError)
}

func showInfo(text string) { box(text, mbOK|mbIconInfo) }

func confirm(text string) bool { return box(text, mbYesNo|mbIconQuestion) == idYes }

// MARK: - Utilidades

func currentUser() string {
	if u, err := user.Current(); err == nil {
		return u.Username // DOMINIO\usuario
	}
	return os.Getenv("USERDOMAIN") + `\` + os.Getenv("USERNAME")
}

func fileExists(path string) bool {
	_, err := os.Stat(path)
	return err == nil
}

// sameFile: o instalado é este mesmo arquivo (abrir o baixado de novo não pede administrador).
func sameFile(a, b string) bool {
	x, err1 := fileHash(a)
	y, err2 := fileHash(b)
	return err1 == nil && err2 == nil && x == y
}

func fileHash(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

func copyFile(from, to string) error {
	src, err := os.Open(from)
	if err != nil {
		return err
	}
	defer src.Close()
	tmp := to + ".new"
	dst, err := os.Create(tmp)
	if err != nil {
		return err
	}
	if _, err := io.Copy(dst, src); err != nil {
		dst.Close()
		return err
	}
	if err := dst.Close(); err != nil {
		return err
	}
	// O antigo pode demorar um instante para soltar o arquivo.
	for i := 0; i < 15; i++ {
		if err = os.Rename(tmp, to); err == nil {
			return nil
		}
		time.Sleep(300 * time.Millisecond)
	}
	return err
}

// MARK: - Atualização automática

// Uma procura um minuto depois de o serviço ligar (dá tempo de a rede subir).
const updateFirstCheck = time.Minute

var updateHTTP = &http.Client{Timeout: 2 * time.Minute}

// autoUpdate procura versão nova uma vez, um minuto depois de ligar (ao entrar no Windows), e no
// "Procurar atualização". Não fica procurando o tempo todo. Só avisa
// (o painel e o menu mostram "Atualizar"). Quando o usuário manda instalar, baixa mostrando o progresso,
// confere o SHA-256, troca o .exe instalado e avisa em `updated` para o serviço se reiniciar.
func autoUpdate(ctx context.Context, updated chan<- struct{}) {
	if Version == "dev" {
		return
	}
	exe, err := os.Executable()
	if err != nil || !strings.EqualFold(filepath.Clean(exe), filepath.Clean(installedExe())) {
		lastUpdate.checked("", fmt.Errorf("só a cópia instalada em %s se atualiza (esta é %s)", installDir(), exe))
		return
	}
	var found *core.Update
	check := func() {
		c, cancel := context.WithTimeout(ctx, 30*time.Second)
		defer cancel()
		u, err := core.CheckUpdate(c, updateHTTP, core.ReleasesURL, Version, runtime.GOARCH)
		if err != nil {
			lastUpdate.checked("", err)
			return
		}
		found = u
		if u == nil {
			lastUpdate.checked("", nil)
		} else {
			lastUpdate.checked(u.Version, nil)
		}
	}
	timer := time.NewTimer(updateFirstCheck)
	defer timer.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-timer.C:
			check() // uma vez ao ligar; depois só no "Procurar atualização"
		case <-checkUpdateNow:
			check()
		case <-installUpdateNow:
			if found == nil {
				check()
			}
			if found == nil {
				continue
			}
			if err := installUpdate(ctx, found); err != nil {
				lastUpdate.installing("", 0, err)
				continue
			}
			lastUpdate.installing("Reiniciando", 1, nil)
			close(updated)
			return
		}
	}
}

func installUpdate(ctx context.Context, u *core.Update) error {
	lastUpdate.installing("Baixando", 0, nil)
	download := filepath.Join(dataDir(), "update.exe")
	if err := core.DownloadUpdate(ctx, updateHTTP, u, download, func(f float64) {
		lastUpdate.installing("Baixando", f, nil)
	}); err != nil {
		return err
	}
	defer os.Remove(download)
	lastUpdate.installing("Instalando", 1, nil)
	// Um .exe em uso não pode ser apagado, mas pode ser renomeado: o atual vira .old e o novo
	// entra no lugar. Se a cópia falhar, o antigo volta.
	target := installedExe()
	old := target + ".old"
	_ = os.Remove(old)
	if err := os.Rename(target, old); err != nil {
		return err
	}
	if err := copyFile(download, target); err != nil {
		_ = os.Remove(target)
		_ = os.Rename(old, target)
		return err
	}
	return nil
}

// afterUpdate roda quando o serviço liga: tira o .exe antigo (se nada mais o usa), atualiza a
// versão em "Aplicativos instalados" e garante que o Windows reinicia o serviço se ele sair.
func afterUpdate() {
	_ = os.Remove(installedExe() + ".old")
	registerUninstall()
	// Instalações de antes dos atalhos ganham os atalhos uma vez (se o usuário apagar depois, não voltam).
	if !fileExists(shortcutsMarker()) {
		createShortcuts()
	}
	m, err := mgr.Connect()
	if err != nil {
		return
	}
	defer m.Disconnect()
	s, err := m.OpenService(serviceName)
	if err != nil {
		return
	}
	defer s.Close()
	_ = s.SetRecoveryActions([]mgr.RecoveryAction{
		{Type: mgr.ServiceRestart, Delay: 5 * time.Second},
		{Type: mgr.ServiceRestart, Delay: 30 * time.Second},
	}, 86400)
}

// startUpdatedTray abre a bandeja com o .exe instalado (a versão nova), já com o painel.
func startUpdatedTray() error {
	cmd := exec.Command(installedExe(), "--tray", "--open")
	cmd.SysProcAttr = &syscall.SysProcAttr{CreationFlags: windows.DETACHED_PROCESS}
	return cmd.Start()
}
