package main

import (
	"bytes"
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"sync"
	"time"

	"github.com/djalmamartins/codelab/connect/internal/core"
	"github.com/djalmamartins/codelab/connect/internal/remote"
)

// O serviço (com permissão para mexer no hosts) e o app da bandeja (usuário comum) conversam por
// HTTP em 127.0.0.1:47802. Cada pedido leva a chave de controle, que fica num arquivo que só
// o sistema, os administradores e o usuário que instalou conseguem ler.
const controlAddr = "127.0.0.1:47802"

// Sem notícia da bandeja por este tempo (fechada, travou, usuário saiu), os nomes saem do hosts.
const heartbeatTimeout = 90 * time.Second

// Backend é o que o painel e a bandeja usam. No Windows é o serviço, via controlClient.
type Backend interface {
	Status() (core.Status, error)
	Pair(address string, port int, code string) error
	Forget(name string) error
	Rescan() error
	InstallUpdate() error
	Heartbeat(active bool) error
	// SetRemote liga ou desliga o acesso de fora da rede; logout também tira este computador da conta.
	SetRemote(on, logout bool) error
}

type remoteRequest struct {
	On     bool `json:"on"`
	Logout bool `json:"logout"`
}

// MARK: - Lado do serviço

type controlServer struct {
	engine *core.Engine
	key    string
	wake   func()

	mu       sync.Mutex
	lastBeat time.Time
	wantsOn  bool
}

func (c *controlServer) handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/status", func(w http.ResponseWriter, r *http.Request) {
		st := c.engine.Status()
		st.Version = Version
		st.Update = lastUpdate.get()
		st.Remote = c.engine.RemoteStatus()
		reply(w, st)
	})
	mux.HandleFunc("/pair", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Address string `json:"address"`
			Port    int    `json:"port"`
			Code    string `json:"code"`
		}
		if !post(w, r, &body) {
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 30*time.Second)
		defer cancel()
		if err := c.engine.Pair(ctx, body.Address, body.Port, body.Code); err != nil {
			fail(w, err.Error())
			return
		}
		reply(w, map[string]bool{"ok": true})
	})
	mux.HandleFunc("/forget", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Name string `json:"name"`
		}
		if !post(w, r, &body) {
			return
		}
		if err := c.engine.Remove(r.Context(), body.Name); err != nil {
			fail(w, err.Error())
			return
		}
		reply(w, map[string]bool{"ok": true})
	})
	mux.HandleFunc("/rescan", func(w http.ResponseWriter, r *http.Request) {
		var body struct{}
		if !post(w, r, &body) {
			return
		}
		c.wake()
		select { // "Procurar atualização" também procura versão nova do app
		case checkUpdateNow <- struct{}{}:
		default:
		}
		reply(w, map[string]bool{"ok": true})
	})
	mux.HandleFunc("/update", func(w http.ResponseWriter, r *http.Request) {
		var body struct{}
		if !post(w, r, &body) {
			return
		}
		select {
		case installUpdateNow <- struct{}{}:
		default:
		}
		reply(w, map[string]bool{"ok": true})
	})
	mux.HandleFunc("/remote", func(w http.ResponseWriter, r *http.Request) {
		var body remoteRequest
		if !post(w, r, &body) {
			return
		}
		var err error
		if body.Logout {
			ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
			defer cancel()
			err = c.engine.LogoutRemote(ctx)
		} else {
			err = c.engine.SetRemote(body.On)
		}
		if err != nil {
			fail(w, err.Error())
			return
		}
		c.wake()
		reply(w, map[string]bool{"ok": true})
	})
	mux.HandleFunc("/heartbeat", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Active bool `json:"active"`
		}
		if !post(w, r, &body) {
			return
		}
		c.mu.Lock()
		c.lastBeat = time.Now()
		c.wantsOn = body.Active
		c.mu.Unlock()
		if c.engine.SetActive(body.Active) {
			c.wake()
		}
		reply(w, map[string]bool{"ok": true})
	})
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != controlAddr || subtle.ConstantTimeCompare([]byte(r.Header.Get("X-CodeLab-Key")), []byte(c.key)) != 1 {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		mux.ServeHTTP(w, r)
	})
}

// watchHeartbeat desliga os nomes quando a bandeja some.
func (c *controlServer) watchHeartbeat(ctx context.Context) {
	ticker := time.NewTicker(10 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			c.mu.Lock()
			alive := c.wantsOn && time.Since(c.lastBeat) < heartbeatTimeout
			c.mu.Unlock()
			if c.engine.SetActive(alive) {
				c.wake()
			}
		}
	}
}

// lastUpdate guarda a última procura de versão nova e o andamento da instalação (o painel mostra).
var lastUpdate updateRecord

type updateRecord struct {
	mu sync.Mutex
	st core.UpdateStatus
	ok bool
}

// checked registra uma procura: a versão nova disponível (ou "" se já está na mais recente) e o erro.
func (r *updateRecord) checked(available string, err error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.ok = true
	r.st.Checked = time.Now()
	r.st.Available = available
	r.st.Latest = available
	r.st.Error = ""
	if err != nil {
		r.st.Error = err.Error()
	}
}

// installing atualiza a etapa da instalação; stage "" termina (com erro, se houver).
func (r *updateRecord) installing(stage string, progress float64, err error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.ok = true
	r.st.Installing = stage != ""
	r.st.Stage = stage
	r.st.Progress = progress
	if err != nil {
		r.st.Error = err.Error()
	} else if stage != "" {
		r.st.Error = ""
	}
}

func (r *updateRecord) get() *core.UpdateStatus {
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.ok {
		return nil
	}
	st := r.st
	return &st
}

// installUpdateNow: o usuário clicou em "Atualizar" (painel ou menu).
var installUpdateNow = make(chan struct{}, 1)

// checkUpdateNow pede ao serviço que procure versão nova já (menu "Procurar atualização").
var checkUpdateNow = make(chan struct{}, 1)

// runEngine: o laço do serviço. Começa desligado até a bandeja dizer que está aberta.
func runEngine(ctx context.Context, key string) error {
	engine := newEngine()
	engine.SetActive(false)
	// DNS local para os curingas (*.cartilha.lab). Sem ele, valem só os nomes do hosts.
	dns := &core.DNSServer{}
	if err := dns.Start(core.DNSAddress); err == nil {
		engine.DNS = dns
		_ = setLabResolver(true)
		defer func() {
			_ = setLabResolver(false)
			dns.Close()
		}()
	}
	wake := make(chan struct{}, 1)
	poke := func() {
		select {
		case wake <- struct{}{}:
		default:
		}
	}
	if node, ok := engine.Remote.(*remote.Manager); ok {
		node.OnRunning = poke // conectou: procura o Mac na hora
	}
	ctl := &controlServer{engine: engine, key: key, wake: poke}
	server := &http.Server{Addr: controlAddr, Handler: ctl.handler(), ReadHeaderTimeout: 5 * time.Second}
	errs := make(chan error, 1)
	go func() { errs <- server.ListenAndServe() }()
	go ctl.watchHeartbeat(ctx)
	go loop(ctx, engine, wake)
	select {
	case <-ctx.Done():
	case err := <-errs:
		if !errors.Is(err, http.ErrServerClosed) {
			return err
		}
	}
	shutdown, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	_ = server.Shutdown(shutdown)
	engine.SetActive(false)
	return nil
}

// MARK: - Lado da bandeja

type controlClient struct {
	key string
}

var controlHTTP = &http.Client{Timeout: 40 * time.Second, Transport: &http.Transport{Proxy: nil}}

func (c controlClient) call(path string, body any, into any) error {
	method := http.MethodGet
	var reader io.Reader
	if body != nil {
		method = http.MethodPost
		data, _ := json.Marshal(body)
		reader = bytes.NewReader(data)
	}
	req, err := http.NewRequest(method, "http://"+controlAddr+path, reader)
	if err != nil {
		return err
	}
	req.Header.Set("X-CodeLab-Key", c.key)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := controlHTTP.Do(req)
	if err != nil {
		return errors.New("o serviço do CodeLab Connect não está rodando. Abra o app de novo pelo menu Iniciar")
	}
	defer resp.Body.Close()
	data, _ := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if resp.StatusCode != http.StatusOK {
		var e struct {
			Error string `json:"error"`
		}
		if json.Unmarshal(data, &e) == nil && e.Error != "" {
			return errors.New(e.Error)
		}
		return errors.New("o serviço recusou o pedido")
	}
	if into != nil {
		return json.Unmarshal(data, into)
	}
	return nil
}

func (c controlClient) Status() (core.Status, error) {
	var st core.Status
	err := c.call("/status", nil, &st)
	return st, err
}

func (c controlClient) Pair(address string, port int, code string) error {
	return c.call("/pair", map[string]any{"address": address, "port": port, "code": code}, nil)
}

func (c controlClient) Forget(name string) error {
	return c.call("/forget", map[string]any{"name": name}, nil)
}

func (c controlClient) Rescan() error { return c.call("/rescan", struct{}{}, nil) }

func (c controlClient) InstallUpdate() error { return c.call("/update", struct{}{}, nil) }

func (c controlClient) SetRemote(on, logout bool) error {
	return c.call("/remote", remoteRequest{On: on, Logout: logout}, nil)
}

func (c controlClient) Heartbeat(active bool) error {
	return c.call("/heartbeat", map[string]any{"active": active}, nil)
}
