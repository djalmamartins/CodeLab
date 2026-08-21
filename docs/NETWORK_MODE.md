# CodeLab Network Mode

## Goal

Network Mode lets a CodeLab project running in XAMPP on the Mac be opened from other devices connected to the same local network.

## Addressing model

CodeLab does not require `.lab` DNS configuration on client devices. Each enabled project is assigned a dedicated LAN port:

`http://<Mac-LAN-IP>:<project-port>`

Example:

`http://192.168.2.165:8081`

This works with ordinary browsers on Windows, macOS, iOS/iPadOS, Android and devices such as Smart TVs that can reach the Mac on the LAN.

## Port allocation

CodeLab scans ports `8081...8999`, excludes ports already assigned in project metadata and checks listening ports before selecting one.

The chosen port is persisted in `.codelab.json`.

## Apache

When Network Mode is enabled for a project CodeLab adds to that project's managed Apache configuration:

- `Listen <port>`
- a `<VirtualHost *:<port>>`
- the project's real `DocumentRoot`
- `AllowOverride All`
- project-specific LAN access/error logs

Disabling Network Mode rewrites the project configuration without that LAN listener and restarts Apache.

## Verification

After applying the Apache configuration CodeLab checks:

1. the active LAN IPv4 address;
2. whether Apache is listening on the assigned port;
3. whether `http://127.0.0.1:<port>/` returns a successful HTTP response.

Project Doctor performs the same checks for enabled projects.

## QR Code

The Network screen generates the QR Code locally with Core Image. No external QR service receives the LAN URL.

## HTTP versus HTTPS

LAN Mode uses HTTP by default. `mkcert` certificates are trusted on the Mac where the local CA is installed, but other devices do not automatically trust that CA. HTTP therefore gives the most predictable cross-device testing experience.

The canonical Mac development URL remains HTTPS (`https://www.<project>.lab`).

## Security

Network Mode is disabled by default. It should be enabled only on trusted private networks.

CodeLab does not:
- configure router port forwarding;
- expose the project through a public tunnel;
- disable the macOS Firewall;
- silently install a CA on other devices.

When the macOS Firewall is enabled, the user may need to approve incoming connections for XAMPP/Apache.

Some guest Wi-Fi networks use client isolation, which prevents devices on the same SSID from communicating. That network policy must be changed on the router/access point if LAN access is blocked.
