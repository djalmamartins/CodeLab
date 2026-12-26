package core

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strconv"
	"time"
)

// Manifest é o que o CodeLab do Mac devolve: os nomes dos projetos liberados e o certificado do HTTPS.
type Manifest struct {
	Server    string   `json:"server"`
	Address   string   `json:"address,omitempty"`
	Addresses []string `json:"addresses,omitempty"`
	// Cada IP do Mac com suas portas (cabo e Wi-Fi têm portas diferentes). Mac 2.5.1+.
	Endpoints            []Endpoint      `json:"endpoints,omitempty"`
	HTTPPort             int             `json:"httpPort"`
	HTTPSPort            int             `json:"httpsPort"`
	LANHTTPPort          int             `json:"lanHTTPPort,omitempty"`
	LANHTTPSPort         int             `json:"lanHTTPSPort,omitempty"`
	Hosts                []string        `json:"hosts"`
	Projects             []SharedProject `json:"projects"`
	CertificateAuthority string          `json:"certificateAuthority,omitempty"`
	// Acesso remoto ligado no Mac: por onde este computador entra na mesma rede privada.
	Remote *RemoteInfo `json:"remote,omitempty"`
}

type Endpoint struct {
	Address   string `json:"address"`
	HTTPPort  int    `json:"httpPort"`
	HTTPSPort int    `json:"httpsPort"`
}

type SharedProject struct {
	Name string `json:"name"`
	URL  string `json:"url"`
	// Subdomínios e domínios extras do projeto (https://status.cartilha.lab…).
	Subdomains []string `json:"subdomains,omitempty"`
	// Logins de teste dos ambientes (Mac 2.5.3+).
	Logins []TestLogin `json:"logins,omitempty"`
}

// TestLogin: usuário de teste de um ambiente, cadastrado no Mac para quem testa saber com que entrar.
type TestLogin struct {
	Label    string `json:"label"`
	URL      string `json:"url"`
	User     string `json:"user"`
	Password string `json:"password"`
	Note     string `json:"note,omitempty"`
}

// ErrUnpaired: o Mac não reconhece mais este computador (foi removido em Ajustes › Rede local).
var ErrUnpaired = errors.New("este computador foi removido no CodeLab do Mac; pareie de novo")

var httpClient = &http.Client{
	Timeout: 4 * time.Second,
	Transport: &http.Transport{
		Proxy:       nil, // nunca passa por proxy: é tudo na rede local
		DialContext: (&net.Dialer{Timeout: 3 * time.Second}).DialContext,
	},
}

// De fora da rede a primeira conexão demora mais (acha o caminho entre os dois roteadores).
var remoteHTTPClient = &http.Client{
	Timeout:   15 * time.Second,
	Transport: &http.Transport{Proxy: nil, DialContext: dial},
}

func clientFor(address string) *http.Client {
	if IsTailscale(address) {
		return remoteHTTPClient
	}
	return httpClient
}

func endpoint(address string, port int, path string) string {
	return "http://" + net.JoinHostPort(address, strconv.Itoa(port)) + path
}

type apiError struct {
	Error string `json:"error"`
}

func decode(resp *http.Response, into any) error {
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		return err
	}
	if resp.StatusCode == http.StatusUnauthorized {
		return ErrUnpaired
	}
	if resp.StatusCode != http.StatusOK {
		var e apiError
		if json.Unmarshal(body, &e) == nil && e.Error != "" {
			return errors.New(e.Error)
		}
		return fmt.Errorf("o CodeLab respondeu %d", resp.StatusCode)
	}
	return json.Unmarshal(body, into)
}

// Hello confere se tem um CodeLab nesse endereço e devolve o nome dele.
func Hello(address string, port int) (string, error) {
	resp, err := clientFor(address).Get(endpoint(address, port, "/v1/hello"))
	if err != nil {
		return "", err
	}
	var reply struct {
		App    string `json:"app"`
		Server string `json:"server"`
	}
	if err := decode(resp, &reply); err != nil {
		return "", err
	}
	if reply.App != "CodeLab" {
		return "", errors.New("não é um CodeLab")
	}
	return reply.Server, nil
}

// Pair troca o código de 6 dígitos por um token permanente.
func Pair(address string, port int, code, device string) (token string, manifest Manifest, err error) {
	body, _ := json.Marshal(map[string]string{"code": code, "device": device})
	resp, err := clientFor(address).Post(endpoint(address, port, "/v1/pair"), "application/json", bytes.NewReader(body))
	if err != nil {
		return "", Manifest{}, err
	}
	var reply struct {
		Token    string   `json:"token"`
		Manifest Manifest `json:"manifest"`
	}
	if err := decode(resp, &reply); err != nil {
		return "", Manifest{}, err
	}
	if reply.Token == "" {
		return "", Manifest{}, errors.New("o CodeLab não devolveu o acesso")
	}
	return reply.Token, reply.Manifest, nil
}

// FetchManifest pede a lista atual.
func FetchManifest(address string, port int, token string) (Manifest, error) {
	req, err := http.NewRequest(http.MethodGet, endpoint(address, port, "/v1/manifest"), nil)
	if err != nil {
		return Manifest{}, err
	}
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := clientFor(address).Do(req)
	if err != nil {
		return Manifest{}, err
	}
	var m Manifest
	if err := decode(resp, &m); err != nil {
		return Manifest{}, err
	}
	return m, nil
}
