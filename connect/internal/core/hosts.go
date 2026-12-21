package core

import (
	"fmt"
	"sort"
	"strings"
)

// Linhas que marcam o bloco do CodeLab Connect no arquivo hosts. Tudo entre elas é do app;
// o resto do arquivo nunca é alterado.
const (
	BlockBegin = "# >>> CodeLab Connect (gerado automaticamente, não edite)"
	BlockEnd   = "# <<< CodeLab Connect"
)

// Entry aponta um nome para o IP do Mac que tem o CodeLab.
type Entry struct {
	Address string
	Host    string
	Server  string
}

// RenderBlock monta o bloco, um nome por linha (o Windows ignora nomes depois do 9º numa linha).
// Sem entradas, devolve "" (o bloco some).
func RenderBlock(entries []Entry) string {
	if len(entries) == 0 {
		return ""
	}
	seen := map[string]bool{}
	var lines []string
	lines = append(lines, BlockBegin)
	current := ""
	for _, e := range entries {
		host := strings.ToLower(strings.TrimSpace(e.Host))
		if host == "" || seen[host] || !ValidHost(host) || !(ValidIPv4(e.Address) || IsCodeLabLoopback(e.Address)) {
			continue
		}
		seen[host] = true
		if e.Server != current {
			lines = append(lines, "# "+sanitizeComment(e.Server))
			current = e.Server
		}
		lines = append(lines, fmt.Sprintf("%s\t%s", e.Address, host))
	}
	lines = append(lines, BlockEnd)
	return strings.Join(lines, "\n")
}

// ReplaceBlock troca (ou tira, se block == "") o bloco do CodeLab dentro do conteúdo do hosts.
// Mantém o estilo de quebra de linha do arquivo (CRLF no Windows).
func ReplaceBlock(content, block string) string {
	newline := "\n"
	if strings.Contains(content, "\r\n") {
		newline = "\r\n"
	}
	lines := strings.Split(strings.ReplaceAll(content, "\r\n", "\n"), "\n")
	var kept []string
	inside := false
	for _, line := range lines {
		trimmed := strings.TrimSpace(line)
		switch {
		case trimmed == BlockBegin:
			inside = true
		case trimmed == BlockEnd:
			inside = false
		case !inside:
			kept = append(kept, line)
		}
	}
	// Sem linhas vazias sobrando no fim.
	for len(kept) > 0 && strings.TrimSpace(kept[len(kept)-1]) == "" {
		kept = kept[:len(kept)-1]
	}
	if block != "" {
		if len(kept) > 0 {
			kept = append(kept, "")
		}
		kept = append(kept, strings.Split(block, "\n")...)
	}
	if len(kept) == 0 {
		return ""
	}
	return strings.Join(kept, newline) + newline
}

// CurrentBlock devolve o bloco do CodeLab que está no arquivo hoje (ou "").
func CurrentBlock(content string) string {
	lines := strings.Split(strings.ReplaceAll(content, "\r\n", "\n"), "\n")
	var block []string
	inside := false
	for _, line := range lines {
		trimmed := strings.TrimSpace(line)
		if trimmed == BlockBegin {
			inside = true
		}
		if inside {
			block = append(block, trimmed)
		}
		if trimmed == BlockEnd {
			break
		}
	}
	return strings.Join(block, "\n")
}

// ValidHost aceita só nomes .lab: o app não deixa um servidor redirecionar google.com, por exemplo.
func ValidHost(host string) bool {
	if len(host) > 253 || !strings.HasSuffix(host, ".lab") {
		return false
	}
	for _, label := range strings.Split(host, ".") {
		if label == "" || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, r := range label {
			if !(r >= 'a' && r <= 'z' || r >= '0' && r <= '9' || r == '-' || r == '_') {
				return false
			}
		}
	}
	return true
}

// ValidIPv4 aceita só endereços de rede local (10/8, 172.16/12, 192.168/16) e do Tailscale (100.64/10),
// a rede privada para abrir os projetos de fora de casa.
func ValidIPv4(address string) bool {
	if allowLoopbackForTests && address == "127.0.0.1" {
		return true
	}
	parts := strings.Split(address, ".")
	if len(parts) != 4 {
		return false
	}
	var n [4]int
	for i, p := range parts {
		if p == "" || len(p) > 3 {
			return false
		}
		v := 0
		for _, r := range p {
			if r < '0' || r > '9' {
				return false
			}
			v = v*10 + int(r-'0')
		}
		if v > 255 {
			return false
		}
		n[i] = v
	}
	switch {
	case n[0] == 10:
		return true
	case n[0] == 172 && n[1] >= 16 && n[1] <= 31:
		return true
	case n[0] == 192 && n[1] == 168:
		return true
	case n[0] == 100 && n[1] >= 64 && n[1] <= 127:
		return true
	}
	return false
}

// IsTailscale: endereço 100.64.0.0/10, usado pelo Tailscale.
func IsTailscale(address string) bool {
	var a, b, c, d int
	if n, err := fmt.Sscanf(address, "%d.%d.%d.%d", &a, &b, &c, &d); err != nil || n != 4 {
		return false
	}
	return a == 100 && b >= 64 && b <= 127 && c >= 0 && c <= 255 && d >= 0 && d <= 255
}

func sanitizeComment(s string) string {
	s = strings.Map(func(r rune) rune {
		if r < 32 || r == 127 {
			return -1
		}
		return r
	}, s)
	if len(s) > 80 {
		s = s[:80]
	}
	return s
}

// SortedHosts é útil para mostrar a lista.
func SortedHosts(entries []Entry) []string {
	var out []string
	for _, e := range entries {
		out = append(out, e.Host)
	}
	sort.Strings(out)
	return out
}

// Só os testes ligam: o servidor de teste escuta em 127.0.0.1.
var allowLoopbackForTests = false
