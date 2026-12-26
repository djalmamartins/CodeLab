package core

import (
	"encoding/json"
	"os"
	"path/filepath"
	"time"
)

// Server é um Mac com CodeLab já pareado.
type Server struct {
	// Nome anunciado por Bonjour ("CodeLab em Mac mini"). Serve para achar o Mac de novo se o IP mudar.
	Name     string    `json:"name"`
	HostName string    `json:"hostName,omitempty"` // ex.: Mac-mini.local
	Address  string    `json:"address"`
	Port     int       `json:"port"`
	Token    string    `json:"token"`
	PairedAt time.Time `json:"pairedAt"`
	// Certificados raiz instalados por causa deste Mac (impressão digital SHA-1, como o Windows mostra).
	Certificates []string `json:"certificates,omitempty"`
	// Última lista recebida, para mostrar e para manter os nomes durante uma falha rápida.
	Manifest *Manifest `json:"manifest,omitempty"`
	Unpaired bool      `json:"unpaired,omitempty"`
}

type State struct {
	Servers []*Server `json:"servers"`
	// Acesso remoto ligado no painel.
	Remote bool `json:"remote,omitempty"`
}

// Store lê e grava o estado num arquivo JSON.
type Store struct {
	Path string
}

func (s Store) Load() (*State, error) {
	data, err := os.ReadFile(s.Path)
	if os.IsNotExist(err) {
		return &State{}, nil
	}
	if err != nil {
		return nil, err
	}
	var st State
	if err := json.Unmarshal(data, &st); err != nil {
		return nil, err
	}
	return &st, nil
}

func (s Store) Save(st *State) error {
	if err := os.MkdirAll(filepath.Dir(s.Path), 0o755); err != nil {
		return err
	}
	data, err := json.MarshalIndent(st, "", "  ")
	if err != nil {
		return err
	}
	tmp := s.Path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, s.Path)
}
