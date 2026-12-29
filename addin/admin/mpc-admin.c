/* MPC One admin page: one-connection-at-a-time HTTP server on :8443.
 * Features not exposed by the MPC UI: BT pair/unpair/status, ALSA seq list,
 * journal tail, reboot. Built armhf; runs from /data/mpc-addins/admin/. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <netinet/in.h>

static void html(const char *title, const char *body) {
    printf("HTTP/1.0 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n");
    printf("<!doctype html><meta name=viewport content=\"width=device-width\"><title>%s</title>"
           "<style>"
           ":root{color-scheme:dark}"
           "body{font:15px/1.5 system-ui,sans-serif;margin:0;background:#16181d;color:#e6e6e6}"
           "header{padding:14px 20px;background:#1f232b;border-bottom:1px solid #2c313a;"
           "font-weight:600;letter-spacing:.4px}"
           "header small{color:#8b93a1;font-weight:400;margin-left:10px}"
           "main{max-width:860px;margin:24px auto;padding:0 20px}"
           "h1{font-size:20px;margin:0 0 14px}"
           ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(240px,1fr));gap:12px}"
           ".card{background:#1f232b;border:1px solid #2c313a;border-radius:10px;padding:14px 16px}"
           ".card h2{font-size:14px;margin:0 0 8px;color:#9fb3d1;text-transform:uppercase;letter-spacing:.6px}"
           "a.btn,button{display:inline-block;margin:4px 6px 0 0;padding:7px 12px;border-radius:8px;"
           "background:#2b3648;color:#e6e6e6;text-decoration:none;border:1px solid #3a465c;font:inherit;cursor:pointer}"
           "a.btn:hover,button:hover{background:#35425a}"
           "pre{background:#10131a;border:1px solid #2c313a;border-radius:10px;padding:12px;"
           "overflow:auto;max-height:70vh;font:12px/1.45 ui-monospace,monospace;white-space:pre-wrap}"
           "footer{margin:26px 0 40px}"
           "footer a{color:#8b93a1}"
           ".row{display:flex;justify-content:space-between;align-items:center;margin:8px 0}"
           ".sw{display:inline-block;width:46px;height:26px;border-radius:13px;background:#3a465c;position:relative}"
           ".sw::after{content:\"\";position:absolute;top:3px;left:3px;width:20px;height:20px;border-radius:50%%;background:#e6e6e6;transition:left .15s}"
           ".sw.on{background:#3f8cff}"
           ".sw.on::after{left:23px}"
           "</style>"
           "<header>MPC One admin<small>%s</small></header>"
           "<main>%s</main>"
           "<footer><a href=/>&laquo; back to index</a></footer>", title, title, body);
}
static int active(const char *unit) {
    char cmd[128]; snprintf(cmd, sizeof cmd, "systemctl is-active %s", unit);
    FILE *p = popen(cmd, "r"); char b[16] = {0}; int a = 0;
    if (p) { if (fgets(b, sizeof b, p)) a = !strncmp(b, "active", 6); pclose(p); }
    return a;
}
static char body[16384]; static size_t bl;
static void add(const char *s) {
    size_t n = strlen(s);
    if (bl + n < sizeof body - 1) { memcpy(body + bl, s, n); bl += n; body[bl] = 0; }
}
static void swrow(const char *unit, const char *label, const char *on, const char *off) {
    int a = active(unit);
    char b[256];
    snprintf(b, sizeof b, "<div class=row><span>%s</span><a class=\"sw%s\" href=\"%s\"></a></div>",
             label, a ? " on" : "", a ? off : on);
    add(b);
}
static void midi(void) {
    FILE *p = popen("cat /proc/asound/seq/clients", "r");
    char line[256];
    bl = 0;
    add("<div class=grid>");
    int open_card = 0;
    while (p && fgets(line, sizeof line, p)) {
        char name[80] = {0};
        char *q = strchr(line, '"');
        if (q) { size_t n = strcspn(q + 1, "\""); if (n > 79) n = 79; memcpy(name, q + 1, n); name[n] = 0; }
        if (q && !strncmp(line, "Client", 6)) {
            if (open_card) { add("</ul></div>"); open_card = 0; }
            add("<div class=card><h2>");
            add(name);
            add("</h2><ul>");
            open_card = 1;
        } else if (!strncmp(line, "  Port", 6)) {
            char *d = strstr(line, "[");
            add("<li>");
            add(name);
            if (d) { char *e = strchr(d, ']'); if (e) { *e = 0; add(" <small>"); add(d); add("</small>"); } }
            add("</li>");
        }
    }
    if (open_card) add("</ul></div>");
    add("</div>");
    if (p) pclose(p);
    html("ALSA seq clients", body);
}
static void sh(const char *cmd, const char *title) {
    char *buf = malloc(65536); size_t n = 0;
    FILE *p = popen(cmd, "r");
    if (p) { while (n < 65000) { size_t r = fread(buf + n, 1, 65536 - n, p); if (!r) break; n += r; } pclose(p); }
    buf[n] = 0;
    char *e = malloc(n * 2 + 16); size_t k = 0;
    for (size_t i = 0; i < n; i++) {
        if (buf[i] == '<') { e[k++] = '&'; e[k++] = '#'; e[k++] = 'l'; e[k++] = 't'; e[k++] = ';'; }
        else if (buf[i] == '>') { e[k++] = '&'; e[k++] = '#'; e[k++] = 'g'; e[k++] = 't'; e[k++] = ';'; }
        else e[k++] = buf[i];
    }
    e[k] = 0;
    html(title, "<pre>");
    fwrite(e, 1, k, stdout);
    printf("</pre>");
    free(buf); free(e);
}
int main(void) {
    signal(SIGCHLD, SIG_IGN);
    int s = socket(AF_INET, SOCK_STREAM, 0);
    int one = 1; setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_addr.s_addr = INADDR_ANY, .sin_port = htons(8443) };
    if (bind(s, (void *)&a, sizeof a) || listen(s, 4)) return 1;
    for (;;) {
        int c = accept(s, 0, 0);
        if (c < 0) continue;
        if (fork() == 0) {
            close(s);
            dup2(c, 1); dup2(c, 2);
            char req[512] = {0};
            read(c, req, sizeof req - 1);
            char *p = strchr(req, ' ');
            char *path = p ? p + 1 : "/";
            char *q = strchr(path, ' ');
            if (q) *q = 0;
            if (!strncmp(path, "/bt/scan", 8)) sh("bluetoothctl --timeout 8 scan on; bluetoothctl devices", "BT scan");
            else if (!strncmp(path, "/bt/pair", 8)) { char m[64] = {0}; char *v = strstr(path, "mac="); if (v) sscanf(v + 4, "%63s", m); char cmd[128]; snprintf(cmd, sizeof cmd, "bluetoothctl pair %s; bluetoothctl trust %s; bluetoothctl devices", m, m); sh(cmd, "BT pair"); }
            else if (!strncmp(path, "/bt/unpair", 10)) { char m[64] = {0}; char *v = strstr(path, "mac="); if (v) sscanf(v + 4, "%63s", m); char cmd[128]; snprintf(cmd, sizeof cmd, "bluetoothctl remove %s; bluetoothctl devices", m); sh(cmd, "BT unpair"); }
            else if (!strncmp(path, "/bt/status", 10)) sh("bluetoothctl show; bluetoothctl devices", "BT status");
            else if (!strncmp(path, "/midi", 5)) midi();
            else if (!strncmp(path, "/log", 4)) sh("journalctl -n 60 --no-pager", "journal");
            else if (!strncmp(path, "/ssh/on", 7)) sh("systemctl enable --now sshd", "ssh on");
            else if (!strncmp(path, "/ssh/off", 8)) sh("systemctl disable --now sshd", "ssh off");
            else if (!strncmp(path, "/svc/", 5)) {
                char name[64] = {0};
                char *v = path + 5;
                char *slash = strchr(v, '/');
                size_t nl = slash ? (size_t)(slash - v) : strlen(v);
                if (nl < sizeof name) { memcpy(name, v, nl); name[nl] = 0; }
                char cmd[160];
                if (slash && !strncmp(slash + 1, "on", 2)) snprintf(cmd, sizeof cmd, "systemctl enable --now %s", name);
                else if (slash && !strncmp(slash + 1, "off", 3)) snprintf(cmd, sizeof cmd, "systemctl disable --now %s", name);
                else snprintf(cmd, sizeof cmd, "systemctl is-enabled %s; systemctl is-active %s", name, name);
                sh(cmd, "service");
            }
            else if (!strncmp(path, "/mux/host", 10)) sh("echo host > /sys/devices/platform/usb-otg-mux/state; cat /sys/devices/platform/usb-otg-mux/state", "mux host");
            else if (!strncmp(path, "/mux/periph", 11)) sh("echo peripheral > /sys/devices/platform/usb-otg-mux/state; cat /sys/devices/platform/usb-otg-mux/state", "mux peripheral");
            else if (!strncmp(path, "/nfs/mount", 10)) {
                char srv[128] = {0}, pth[128] = {0}, mp[128] = "/mnt/nfs";
                char *v;
                v = strstr(path, "server="); if (v) sscanf(v + 7, "%127s", srv);
                v = strstr(path, "path=");   if (v) sscanf(v + 5, "%127s", pth);
                v = strstr(path, "mp=");     if (v) sscanf(v + 3, "%127s", mp);
                char cmd[320];
                snprintf(cmd, sizeof cmd, "mkdir -p %s; mount -t nfs %s:%s %s; mount | grep %s", mp, srv, pth, mp, mp);
                sh(cmd, "nfs mount");
            }
            else if (!strncmp(path, "/nfs/unmount", 12)) {
                char mp[128] = "/mnt/nfs";
                char *v = strstr(path, "mp="); if (v) sscanf(v + 3, "%127s", mp);
                char cmd[200];
                snprintf(cmd, sizeof cmd, "umount %s; mount | grep %s || echo unmounted", mp, mp);
                sh(cmd, "nfs unmount");
            }
            else if (!strncmp(path, "/nfs/list", 9)) sh("mount | grep -E 'nfs|cifs' || echo none", "network mounts");
            else if (!strncmp(path, "/reboot", 7)) { sh("reboot", "rebooting"); }
            else {
                bl = 0;
                add("<div class=grid>"
                "<div class=card><h2>Bluetooth</h2>"
                "<a class=btn href=/bt/status>status</a><a class=btn href=/bt/scan>scan</a>"
                "<p>pair: /bt/pair?mac=AA:BB:CC:DD:EE:FF</p></div>"
                "<div class=card><h2>MIDI</h2><a class=btn href=/midi>ALSA seq clients</a></div>"
                "<div class=card><h2>System</h2>"
                "<a class=btn href=/log>journal</a><a class=btn href=/reboot>reboot</a></div>"
                "<div class=card><h2>Services</h2>");
                swrow("sshd", "SSH", "/ssh/on", "/ssh/off");
                swrow("az01-network-midi.service", "network MIDI", "/svc/az01-network-midi.service/on", "/svc/az01-network-midi.service/off");
                swrow("az0x-webserver.service", "web server", "/svc/az0x-webserver.service/on", "/svc/az0x-webserver.service/off");
                swrow("az01-script-runner.service", "script runner", "/svc/az01-script-runner.service/on", "/svc/az01-script-runner.service/off");
                add("</div><div class=card><h2>USB mux</h2>"
                "<a class=btn href=/mux/host>host</a><a class=btn href=/mux/periph>peripheral</a></div>"
                "<div class=card><h2>Network mounts</h2>"
                "<p>nfs: /nfs/mount?server=HOST&amp;path=/export&amp;mp=/mnt/nfs | "
                "<a class=btn href=/nfs/list>list</a></p></div>"
                "</div>");
                html("MPC admin", body);
            }
            fflush(stdout);
            char drain[512];
            while (read(c, drain, sizeof drain) > 0) {}
            close(c);
            _exit(0);
        }
        close(c);
    }
}