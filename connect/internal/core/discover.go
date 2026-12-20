package core

import (
	"context"
	"strings"
	"time"

	"github.com/grandcat/zeroconf"
)

const ServiceType = "_codelab._tcp"

// Found é um CodeLab anunciado na rede por Bonjour.
type Found struct {
	Name      string   `json:"name"`
	HostName  string   `json:"hostName"`
	Addresses []string `json:"addresses"`
	Port      int      `json:"port"`
}

// Discover procura CodeLabs na rede local por alguns segundos.
func Discover(ctx context.Context, wait time.Duration) ([]Found, error) {
	resolver, err := zeroconf.NewResolver(nil)
	if err != nil {
		return nil, err
	}
	entries := make(chan *zeroconf.ServiceEntry, 16)
	ctx, cancel := context.WithTimeout(ctx, wait)
	defer cancel()
	if err := resolver.Browse(ctx, ServiceType, "local.", entries); err != nil {
		return nil, err
	}
	byName := map[string]*Found{}
	var order []string
	for {
		select {
		case <-ctx.Done():
			out := make([]Found, 0, len(order))
			for _, name := range order {
				out = append(out, *byName[name])
			}
			return out, nil
		case e, ok := <-entries:
			if !ok {
				entries = nil
				continue
			}
			if e == nil {
				continue
			}
			name := UnescapeInstance(e.Instance)
			f, exists := byName[name]
			if !exists {
				f = &Found{Name: name}
				byName[name] = f
				order = append(order, name)
			}
			f.HostName = strings.TrimSuffix(e.HostName, ".")
			f.Port = e.Port
			for _, ip := range e.AddrIPv4 {
				addr := ip.String()
				if ValidIPv4(addr) && !contains(f.Addresses, addr) {
					f.Addresses = append(f.Addresses, addr)
				}
			}
		}
	}
}

// UnescapeInstance desfaz o escape de DNS-SD ("CodeLab\ em\ Mac" ou "\032").
func UnescapeInstance(s string) string {
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+3 < len(s) && isDigit(s[i+1]) && isDigit(s[i+2]) && isDigit(s[i+3]) {
			b.WriteByte(byte(int(s[i+1]-'0')*100 + int(s[i+2]-'0')*10 + int(s[i+3]-'0')))
			i += 3
			continue
		}
		if s[i] == '\\' && i+1 < len(s) {
			b.WriteByte(s[i+1])
			i++
			continue
		}
		b.WriteByte(s[i])
	}
	return b.String()
}

func isDigit(c byte) bool { return c >= '0' && c <= '9' }

func contains(list []string, v string) bool {
	for _, x := range list {
		if x == v {
			return true
		}
	}
	return false
}
