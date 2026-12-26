# CodeLab 2

App nativo para macOS que monta e gerencia um ambiente local de desenvolvimento PHP em **Docker**.
Você escolhe o nome e onde a pasta do projeto fica, e o CodeLab cria tudo: a pasta, o domínio
`https://<nome>.lab`, o certificado HTTPS, o virtual host do Apache e o banco `<nome>_db`.

A versão 1 (app sobre o XAMPP) está preservada na branch [`v1`](../../tree/v1) e na tag `v1.0.0`.

## O que vem no ambiente

| Serviço | Para quê | Endereço |
|---|---|---|
| Apache 2.4 | Serve todos os projetos | `https://<nome>.lab:8743`, `www.<nome>.lab`, `*.<nome>.lab` |
| PHP-FPM 8.1, 8.2, 8.3 ou 8.4 | Um container por projeto, com o nome do projeto | container `<nome>` |
| MariaDB 11.4 | Bancos dos projetos | `db:3306` no PHP, `127.0.0.1:3317` no Mac (root / root) |
| phpMyAdmin | Administrar os bancos | `https://phpmyadmin.lab:8743` |
| Mailpit | Todo e-mail enviado pelo PHP fica preso aqui | `https://mail.lab:8743` |
| DNS local | Responde `*.lab` com 127.0.0.1 e recusa todo o resto | `127.0.0.1:1053` |

Tudo escuta só em `127.0.0.1`: nada fica acessível pela rede, a não ser os projetos que você liberar (veja [Abrir os projetos de outro computador](#abrir-os-projetos-de-outro-computador)). As portas padrão (HTTP 8780, HTTPS 8743,
MariaDB 3317, DNS 1053) foram escolhidas para não brigar com outros ambientes Docker; dá para mudar em **Ajustes**.

Cada projeto ganha o próprio container de PHP com o nome do projeto (o mesmo da pasta), então no
Docker Desktop você vê `agenda-escolar`, `loja`, etc. Apache, banco, DNS e Mailpit são compartilhados.

## Requisitos

- macOS 26 (Tahoe) em Apple Silicon. A interface usa o Liquid Glass, que só existe a partir do macOS 26.
- Xcode 26 (ou as Command Line Tools) para compilar.
- Go (`brew install go`) para compilar o acesso remoto e o CodeLab Connect.
- Homebrew, Docker Desktop (ou OrbStack), mkcert e Git. Na primeira abertura, a tela
  **Preparar este Mac** confere o que falta e instala com a sua permissão: mkcert e Git em segundo plano,
  e Homebrew e Docker Desktop pelo Terminal, porque pedem a senha de administrador.

## Compilar e instalar

```bash
./scripts/create-signing-identity.sh   # uma vez: certificado local "CodeLab Local" no Keychain
./scripts/build-app.sh
mv dist/CodeLab.app /Applications/
```

Para gerar o instalador (DMG com o app e a linha de comando): `./scripts/make-dmg.sh`.
O arquivo fica em `dist/CodeLab-2.0.0.dmg`.

O certificado local deixa a assinatura do app igual entre um build e outro. Sem ele, o build é
assinado ad-hoc e o macOS volta a pedir acesso às pastas a cada versão nova.

Para desenvolver: `swift run CodeLab`.

## Atualizações

O CodeLab procura versões novas nas [releases do GitHub](https://github.com/djalmamartins/CodeLab/releases) ao abrir e a cada 6 horas. Quando há uma, aparece uma faixa no rodapé e o item na barra de menus; "Atualizar" baixa o DMG, confere o SHA-256 publicado e a assinatura (mesmo identificador e mesmo certificado do app instalado), troca o app em Aplicativos e reabre. Também há **CodeLab › Procurar atualizações…** e a opção em Ajustes.

Só releases publicadas viram atualização; commits e PRs não. Para publicar, no Mac, na `main`:

```bash
./scripts/release.sh 2.1.0 notas.md   # ou sem notas.md: lista os commits desde a última tag
```

O script troca o número em `Sources/CodeLabCore/Version.swift`, compila, assina com "CodeLab Local", gera o DMG, cria a tag e a release. Trocar o app não derruba os sites; se a versão nova mudar a configuração do Docker, o app avisa e aplica quando você clicar em "Aplicar agora".

## Primeiro uso

1. Abra o Docker Desktop.
2. No CodeLab, em **Ambiente**, siga a lista "Configuração do Mac":
   - **Domínios .lab**: cria `/etc/resolver/lab` (pede a senha uma vez).
   - **HTTPS confiável**: confia na autoridade local do mkcert (pede a senha uma vez).
3. Clique em **Iniciar**. Na primeira vez as imagens são construídas, o que leva alguns minutos.
4. Clique em **+** para criar um projeto, ou em **⋯ › Adotar pasta existente** para registrar um
   projeto que já existe (por exemplo, do `htdocs` do XAMPP). Adotar não altera nenhum arquivo.

Na tela de cada projeto há botões para abrir no navegador, no Finder, no editor (VS Code por padrão,
muda nos Ajustes) e o **Terminal do projeto**, que abre um shell dentro do container do projeto com a
versão certa do PHP, composer e git (faz o papel de um SSH local). Também há a lista de arquivos e o
log de erros do Apache.

**Subdomínios**: por padrão qualquer `*.<nome>.lab` abre o site principal. Em **Subdomínios › Editar…**
você cria, por exemplo, `api.loja.lab` e escolhe o destino:

- **Pasta**: serve outra pasta (relativa ao projeto, como `api/public`, ou qualquer pasta dentro da pasta
  visível para o Docker), com o PHP do projeto. Se a pasta não existir, o CodeLab cria.
- **Redirecionar**: o navegador vai para outro endereço, mantendo o caminho (302).
- **Encaminhar**: o Apache busca a resposta em outro serviço e devolve com o domínio .lab, inclusive
  WebSocket. Para algo rodando no Mac (Vite, Node) use `http://host.docker.internal:5173`; para um
  container, o nome dele.

O certificado HTTPS do projeto já cobre `*.<nome>.lab`, então os subdomínios saem com HTTPS sem passo extra.

**Servidores (SSH)**: em **Servidores › Editar…** você cadastra onde o projeto roda de verdade
(produção, homologação…): endereço, porta, usuário, a pasta do projeto no servidor e como entrar,
por **chave SSH** (um arquivo como `~/.ssh/id_ed25519`; em branco usa as chaves padrão e o ssh-agent)
ou por **senha**. A senha vai para o Keychain do Mac, nunca para o `projects.json`; na primeira conexão o
macOS pode perguntar se o `security` pode ler a senha (clique em **Permitir Sempre**). **Testar conexão**
entra, confere a pasta e sai. Depois, o botão com o nome do servidor abre o Terminal já conectado e na
pasta do projeto. Na primeira conexão a identidade do servidor fica em `~/.ssh/known_hosts`; se ela mudar
depois, o SSH recusa.

Um projeto pode responder por **outros domínios .lab** além de `<nome>.lab` (por exemplo,
`talk.connect.lab`). Esses projetos são carregados antes, então vencem curingas como `*.connect.lab`.
Respostas em streaming (SSE) saem do PHP sem buffer.

A tela **Ambiente** mostra todos os ambientes Docker do Mac (inclusive os que não são do CodeLab),
com botões para ligar e parar. Parar usa `docker compose stop`: nada é apagado.

## Abrir os projetos de outro computador

Um Windows (ou outro computador) na **mesma rede** do Mac pode abrir os projetos liberados, como
`https://status.cartilha.lab/novidade`, com o **CodeLab Connect**.

**No Mac**

1. **CodeLab › Ajustes › Rede local** › ligue **Compartilhar projetos na rede**.
2. Na tela de cada projeto que quiser mostrar, ligue **Liberar na rede** (ex.: cartilha, cbc, code; deixe o Connect desligado).
3. Clique em **Parear um computador…**: aparece um código de 6 dígitos (vale 10 minutos, para um computador).

**No Windows**

1. Baixe o instalador: [CodeLabConnect-Setup.exe](https://github.com/djalmamartins/CodeLab/releases/latest/download/CodeLabConnect-Setup.exe)
   (Windows ARM: `CodeLabConnect-Setup-arm64.exe`, na mesma release). Abra e confirme **Instalar**. O Windows pede
   permissão de administrador uma vez: o app vai para Arquivos de Programas, ganha atalhos na Área de Trabalho e no
   menu Iniciar, e instala o serviço que atualiza o arquivo `hosts` e o certificado do HTTPS. O arquivo baixado pode
   ser apagado depois. Para gerar localmente: `./scripts/build-connect.sh` (em `dist/connect/`).
2. O painel abre numa janela própria (WebView2, que já vem no Windows 10 e 11) e mostra o Mac encontrado na rede. Digite o código e clique em **Parear**.
3. Pronto: o ícone do CodeLab fica colorido na bandeja (perto do relógio) e o menu dele lista os projetos.

**De fora da rede (acesso remoto)**

Os mesmos projetos liberados abrem de qualquer lugar (4G, outro Wi-Fi), com conexão criptografada e sem abrir
portas no roteador. O motor do Tailscale já vem dentro do CodeLab e do CodeLab Connect: não precisa instalar nada.

1. No Mac: **Ajustes › Rede local** › ligue **Acesso remoto** › **Entrar na conta…** (uma conta Tailscale; só na primeira vez).
2. No Windows, com os dois na mesma rede: no painel, **Acesso remoto › Ligar** › **Entrar na conta…**, com a **mesma conta**.
3. Fora de casa, o Connect acha o Mac sozinho. Na mesma rede, continua indo direto pela rede local.

- O auxiliar `codelab-remote` (dentro do CodeLab.app) entra na rede privada da conta e repassa só três portas para o
  `127.0.0.1` do Mac: 47801 (pareamento), 47880 e 47843 (Apache dos projetos liberados). Banco, phpMyAdmin, Mailpit e
  projetos não liberados não ficam acessíveis. Outros aparelhos da mesma conta alcançam essas três portas.
- Só funciona com o CodeLab aberto no Mac e o ícone do Connect na bandeja.
- **Servidor próprio (Headscale)**: Ajustes › Rede local › Servidor próprio, no Mac. O Windows recebe o endereço do Mac
  na próxima vez que os dois se falarem e passa a usar o mesmo servidor.
- A identidade de cada computador fica em `~/Library/Application Support/CodeLab/remote` (Mac) e em
  `C:\ProgramData\CodeLab Connect\remote` (só o sistema e os administradores leem). **Sair da conta** apaga.
  Antes de desinstalar, saia da conta, ou remova o aparelho no painel do Tailscale.
- Os registros de funcionamento que o Tailscale manda por padrão ficam desligados.
- O Tailscale instalado à parte nos dois computadores também continua funcionando.

Como funciona e o que fica protegido:

- O Apache ganha uma entrada só para a rede, publicada **só no IP do Mac** nas portas 47880 (HTTP) e 47843 (HTTPS),
  nunca em `0.0.0.0`. Só os projetos liberados escutam nela; phpMyAdmin, Mailpit, MariaDB e os projetos não
  liberados respondem 403 pela rede. (As 80/443 do Mac não servem: o Docker Desktop já as ocupa para o `127.0.0.1`.)
  Antes de publicar, o CodeLab testa as portas com um container descartável; se o Docker recusar, avisa e não mexe no Apache.
- No Windows, o CodeLab Connect faz a ponte: os nomes `.lab` apontam para `127.77.0.1` (um endereço local por Mac
  pareado) e o app repassa as portas 80/443 desse endereço para 47880/47843 do Mac, sem abrir o HTTPS. Para o
  navegador, o endereço continua `https://status.cartilha.lab`, sem porta. Se outro programa ocupar a 80 ou a 443
  do Windows (IIS, XAMPP), o painel avisa.
- O app do Mac anuncia `_codelab._tcp` por Bonjour e responde na porta 47801 só a quem pareou com o código
  (5 tentativas erradas invalidam o código). Ajustes › Rede local mostra os computadores pareados e tem **Remover**.
- O Windows recebe a lista de nomes e o certificado raiz público do mkcert (a chave nunca sai do Mac) e põe os nomes
  num bloco marcado do `hosts`. Os nomes só valem **enquanto o ícone está na bandeja** e o Mac responde:
  ao clicar em **Sair**, ou quando o Mac não responde (nem pelo acesso remoto), eles saem do `hosts` sozinhos.
- Curingas como `*.connect.lab` não cabem no `hosts`: vão os nomes conhecidos (principal, `www`, domínios extras,
  subdomínios e os já registrados no Mac).
- Atualizações: o serviço confere as versões publicadas no GitHub uma vez ao ligar (entrar no Windows) e quando
  você clica em **Procurar atualização** no menu do ícone. Não fica procurando o tempo todo.
  Quando há versão nova, o menu do ícone e o painel mostram **Atualizar**. Ao clicar, ele baixa o `.exe` da release
  com uma barra de progresso, confere o SHA-256 publicado pelo GitHub e reinicia o app já na versão nova.
  O workflow `connect-release.yml` anexa os `.exe` quando uma versão é publicada. Sem SHA-256, não atualiza.
- Desinstalar: menu da bandeja › **Desinstalar…** ou Configurações do Windows › Aplicativos. Tira o serviço,
  os nomes do `hosts` e os certificados.
- Na primeira visita, digite o endereço com `https://` (o Chrome e o Edge tratam `cartilha.lab` sem `https://` como busca).
  Se o Mac não aparecer, o painel aceita o IP dele (Ajustes › Rede local › Endereço deste Mac).

## Onde ficam as coisas

- Projetos: em qualquer pasta dentro da sua pasta de usuário (o Docker monta `~` com o mesmo caminho
  dentro dos containers). Dá para mudar em **Ajustes › Pasta visível para o Docker**.
- Dados do CodeLab: `~/Library/Application Support/CodeLab/` (`projects.json`, `settings.json` e o
  ambiente Docker em `environment/`, com os vhosts, certificados e logs gerados).

## Linha de comando

As mesmas operações do app, úteis no Terminal:

```bash
swift run codelab-cli setup            # instala o ambiente
swift run codelab-cli up               # liga
swift run codelab-cli create loja --in ~/Sites --php 8.3
swift run codelab-cli adopt ~/Sites/site-antigo --php 8.1
swift run codelab-cli domain talk add talk.connect.lab
swift run codelab-cli sub loja add api --pasta api/public
swift run codelab-cli sub loja add docs --redirect https://exemplo.com/docs
swift run codelab-cli sub loja add app --proxy http://host.docker.internal:5173
swift run codelab-cli sub loja remove docs
swift run codelab-cli list
swift run codelab-cli shell loja      # shell dentro do container do projeto
swift run codelab-cli ssh loja Produção  # entra por SSH no servidor cadastrado no app
swift run codelab-cli envs            # todos os ambientes Docker do Mac
swift run codelab-cli status
swift run codelab-cli down
```

## Estrutura do código

```text
environment/            docker compose, imagens do Apache, PHP e DNS
Sources/CodeLabCore/    lógica sem interface (projetos, vhosts, mkcert, Docker); roda e é testada no Linux também
Sources/CodeLab/        app SwiftUI com Liquid Glass
Sources/codelab-cli/    linha de comando
Tests/                  testes do núcleo (swift test)
scripts/build-app.sh    gera dist/CodeLab.app
```

## O que mudou em relação à v1

- O ambiente roda em Docker: nada de editar o `httpd.conf` do XAMPP, nem Homebrew dnsmasq, nem senha a cada mudança.
- Comandos externos leem a saída enquanto rodam (a v1 travava com saídas grandes, como exportar um banco).
- Os dois passos que precisam de administrador rodam um script em arquivo, sem camadas de aspas.
- Remover um projeto nunca apaga arquivos nem banco.
