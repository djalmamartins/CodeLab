# CodeLab Protected Repair 0.9.7

Repair is a targeted recovery workflow. It is intentionally different from Integrate.

## Safety model

Before Repair changes anything, CodeLab creates a normal 0.9.6 configuration snapshot.

Repair never deletes project source code and never recreates an entire existing project. Existing `index.php`, `index.html`, `.htaccess`, Git repository and database content are preserved.

## Targeted repairs

Repair can:

- create an entry point only if none exists;
- create `.htaccess` only when missing;
- apply `u+rwX,go+rX` permissions;
- initialize a missing Git repository when Git is enabled;
- confirm/create the configured MariaDB database with no table/data replacement;
- create a missing mkcert certificate/key;
- rewrite `.codelab.json` to the repaired CodeLab-managed state;
- repair CodeLab's `.lab` dnsmasq/resolver entries;
- rebuild only `etc/extra/codelab/<project>.conf`;
- validate Apache configuration with `apachectl -t`;
- restart only Apache through the existing CodeLab VirtualHost workflow.

## Port conflicts

For an enabled LAN project CodeLab inspects the process listening on the configured port.

If the listener is Apache (`httpd`/`apache2`), the port is treated as CodeLab-compatible. If another process owns the port, Repair allocates a free CodeLab port instead of stopping or killing the other application.

## Manual configuration preservation

Repair does not rewrite arbitrary manual Apache VirtualHosts. It operates on the project file inside XAMPP `etc/extra/codelab/`.

## DNS privileges

Repairing `.lab` DNS is a system-changing action and therefore goes through macOS administrator authorization. It changes only CodeLab's resolver/dnsmasq entries and flushes the local DNS cache.

## Verification

After Repair, the app refreshes project state, network status and backups, then runs Project Doctor again. The Diagnostics card shows every Repair action and whether it succeeded.
