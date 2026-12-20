package core

import (
	"encoding/binary"
	"net"
	"strings"
	"sync"
)

// DNS local para os curingas: o arquivo hosts não aceita *.cartilha.lab, então o app responde
// ele mesmo qualquer nome dentro de um domínio liberado (status.cartilha.lab, erp.connect.lab…).
// No Windows uma regra NRPT manda só as consultas .lab para cá; o resto da internet não passa aqui.

// DNSAddress é onde o DNS local escuta.
const DNSAddress = "127.77.0.53:53"

type DNSServer struct {
	mu      sync.RWMutex
	domains map[string]string // domínio → endereço local (127.77.0.N)
	conn    net.PacketConn
}

// Set troca a tabela: cada domínio vale para ele e para tudo abaixo dele.
func (d *DNSServer) Set(domains map[string]string) {
	d.mu.Lock()
	d.domains = domains
	d.mu.Unlock()
}

// Lookup acha o endereço de um nome, pelo domínio mais longo que casar.
func (d *DNSServer) Lookup(name string) (string, bool) {
	name = strings.TrimSuffix(strings.ToLower(name), ".")
	d.mu.RLock()
	defer d.mu.RUnlock()
	best, addr := "", ""
	for domain, a := range d.domains {
		if (name == domain || strings.HasSuffix(name, "."+domain)) && len(domain) > len(best) {
			best, addr = domain, a
		}
	}
	return addr, best != ""
}

// Start escuta em DNSAddress (ou no endereço dado, nos testes).
func (d *DNSServer) Start(address string) error {
	conn, err := net.ListenPacket("udp", address)
	if err != nil {
		return err
	}
	d.mu.Lock()
	d.conn = conn
	d.mu.Unlock()
	go d.serve(conn)
	return nil
}

func (d *DNSServer) Close() {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.conn != nil {
		d.conn.Close()
		d.conn = nil
	}
}

func (d *DNSServer) serve(conn net.PacketConn) {
	buf := make([]byte, 1500)
	for {
		n, from, err := conn.ReadFrom(buf)
		if err != nil {
			return
		}
		if reply := d.Answer(buf[:n]); reply != nil {
			conn.WriteTo(reply, from)
		}
	}
}

// Answer monta a resposta a uma consulta DNS (só A; AAAA e outros tipos voltam vazios).
func (d *DNSServer) Answer(query []byte) []byte {
	if len(query) < 12 || binary.BigEndian.Uint16(query[4:6]) != 1 {
		return nil
	}
	name, end, ok := readName(query, 12)
	if !ok || end+4 > len(query) {
		return nil
	}
	qtype := binary.BigEndian.Uint16(query[end : end+2])
	question := query[12 : end+4]

	reply := make([]byte, 12, 12+len(question)+16)
	copy(reply, query[:2])
	flags := uint16(0x8000 | 0x0400)                      // resposta, autoritativa
	flags |= binary.BigEndian.Uint16(query[2:4]) & 0x0100 // repete RD
	addr, found := d.Lookup(name)
	if !found {
		flags |= 3 // NXDOMAIN
	}
	binary.BigEndian.PutUint16(reply[2:4], flags)
	binary.BigEndian.PutUint16(reply[4:6], 1)
	reply = append(reply, question...)
	if found && qtype == 1 {
		ip := net.ParseIP(addr).To4()
		if ip != nil {
			binary.BigEndian.PutUint16(reply[6:8], 1)
			reply = append(reply, 0xC0, 0x0C, 0, 1, 0, 1, 0, 0, 0, 30, 0, 4)
			reply = append(reply, ip...)
		}
	}
	return reply
}

func readName(msg []byte, offset int) (string, int, bool) {
	var labels []string
	for offset < len(msg) {
		size := int(msg[offset])
		if size == 0 {
			return strings.Join(labels, "."), offset + 1, true
		}
		if size&0xC0 != 0 || offset+1+size > len(msg) {
			return "", 0, false
		}
		labels = append(labels, string(msg[offset+1:offset+1+size]))
		offset += 1 + size
	}
	return "", 0, false
}
