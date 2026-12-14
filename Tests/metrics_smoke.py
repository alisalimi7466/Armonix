import json, socket, subprocess, tempfile, pathlib, time, threading, http.server, urllib.request

def port():
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        return sock.getsockname()[1]

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        data = b'jet-local-check' * 1024
        self.send_response(200)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def log_message(self, *args):
        pass

config = json.loads(pathlib.Path('work/checks/generated-config.json').read_text())
socks, metrics = port(), port()
config['inbounds'][0]['port'] = socks
config['metrics']['listen'] = f'127.0.0.1:{metrics}'
server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
with tempfile.TemporaryDirectory(dir='work/checks') as directory:
    path = pathlib.Path(directory)/'config.json'
    path.write_text(json.dumps(config))
    with open(pathlib.Path(directory)/'core.log', 'w') as log:
        child = subprocess.Popen(['Vendor/Xray/xray', 'run', '-config', str(path)], stdout=log, stderr=log)
        try:
            opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
            for _ in range(30):
                try:
                    with opener.open(f'http://127.0.0.1:{metrics}/debug/vars', timeout=1) as response:
                        response.read()
                    break
                except OSError:
                    time.sleep(.1)
            result = subprocess.run(['/usr/bin/curl', '--disable', '--silent', '--show-error', '--fail', '--noproxy', '', '--proxy', f'socks5h://127.0.0.1:{socks}', '--max-time', '5', f'http://127.0.0.1:{server.server_port}/'], capture_output=True, check=True)
            assert result.stdout == b'jet-local-check' * 1024
            with opener.open(f'http://127.0.0.1:{metrics}/debug/vars', timeout=2) as response:
                data = json.load(response)
            personal = data['stats']['inbound']['personal-socks']
            assert personal['downlink'] >= 14336, personal
            assert personal['uplink'] > 0, personal
            print('PASS: local HTTP request over real SOCKS5; real inbound upload/download counters')
        finally:
            child.terminate()
            child.wait(timeout=5)
            server.shutdown()
