
#!/bin/sh

echo "SERVER_PORT=$SERVER_PORT"

# Download Baihu using Node.js instead of wget
node <<'NODE'
const https = require('https');
const fs = require('fs');

const url = 'https://github.com/engigu/baihu-panel/releases/download/v1.7.0/baihu-linux-amd64.tar.gz';
const output = '/tmp/baihu.tar.gz';

function download(url, redirects = 0) {
    if (redirects > 10) {
        console.error('Too many redirects');
        process.exit(1);
    }

    https.get(url, res => {
        if ([301, 302, 303, 307, 308].includes(res.statusCode)) {
            res.resume();
            if (!res.headers.location) {
                console.error('Redirect location missing');
                process.exit(1);
            }
            return download(new URL(res.headers.location, url).href, redirects + 1);
        }

        if (res.statusCode !== 200) {
            console.error('Download failed, HTTP:', res.statusCode);
            res.resume();
            process.exit(1);
        }

        const file = fs.createWriteStream(output);
        res.pipe(file);

        file.on('finish', () => {
            file.close(() => {
                console.log('Baihu download completed.');
            });
        });

        file.on('error', err => {
            console.error('File write error:', err);
            process.exit(1);
        });

        res.on('error', err => {
            console.error('Download error:', err);
            process.exit(1);
        });

    }).on('error', err => {
        console.error('HTTPS error:', err);
        process.exit(1);
    });
}

download(url);
NODE

if [ ! -s /tmp/baihu.tar.gz ]; then
    echo "ERROR: Baihu download failed"
    exit 1
fi

tar -xzf /tmp/baihu.tar.gz
rm -f /tmp/baihu.tar.gz

chmod +x baihu-linux-amd64

export BH_SERVER_HOST=0.0.0.0
export BH_SERVER_PORT="${PORT:-3000}"

echo "Starting Baihu on port: $BH_SERVER_PORT"

# Start Baihu and save all startup logs
./baihu-linux-amd64 server > /tmp/baihu-out.log 2>&1 &
BAIHU_PID=$!

echo "Waiting for Baihu..."

# Wait for HTTP service
i=0
while true; do
    HTTP_STATUS=$(node -e '
const http = require("http");
const req = http.get("http://127.0.0.1:" + process.env.BH_SERVER_PORT + "/", res => {
    console.log(res.statusCode);
    res.resume();
});
req.setTimeout(2000, () => {
    req.destroy();
    process.exit(1);
});
req.on("error", () => process.exit(1));
' 2>/dev/null || true)

    if [ -n "$HTTP_STATUS" ]; then
        break
    fi

    if ! kill -0 "$BAIHU_PID" 2>/dev/null; then
        echo "ERROR: Baihu process exited"
        exit 1
    fi

    i=$((i + 1))
    if [ "$i" -ge 60 ]; then
        echo "ERROR: Baihu startup timeout"
        exit 1
    fi

    sleep 1
done

sleep 2

# Extract initial admin password from startup logs
echo "Extracting initial admin password..."

DEFAULT_PASSWORD=$(tail -n 100 /tmp/baihu-out.log \
    | grep -oP '密\s*码:\s*\K[^,[:space:]]+' \
    | tail -n 1 || true)

if [ -z "$DEFAULT_PASSWORD" ]; then

    echo "ERROR: Initial password not found in startup logs"
else
    echo "Initial admin password found."


    # Login with initial password
    DEFAULT_PASSWORD="$DEFAULT_PASSWORD" node -e '
const http = require("http");
const fs = require("fs");

const data = JSON.stringify({
    username: "admin",
    password: process.env.DEFAULT_PASSWORD
});

const req = http.request({
    hostname: "127.0.0.1",
    port: process.env.BH_SERVER_PORT,
    path: "/api/v1/auth/login",
    method: "POST",
    headers: {
        "Content-Type": "application/json",
        "Content-Length": Buffer.byteLength(data)
    }
}, res => {
    const cookies = res.headers["set-cookie"] || [];
    fs.writeFileSync("/tmp/baihu-cookies.txt", cookies.join("\n"));
    console.log("Login HTTP status:", res.statusCode);
    res.resume();
});

req.on("error", err => {
    console.error(err);
    process.exitCode = 1;
});
req.end(data);
'

    # Verify login cookie
    if grep -q 'BHToken' /tmp/baihu-cookies.txt; then

        echo "Admin login successful."
        echo "Resetting admin password..."

        # Change admin password
        RESET_RESPONSE=$(
          DEFAULT_PASSWORD="$DEFAULT_PASSWORD" \
          BAIHU_ADMIN_PASSWORD="$BAIHU_ADMIN_PASSWORD" \
          node -e '
const http = require("http");

const data = JSON.stringify({
    old_password: process.env.DEFAULT_PASSWORD,
    new_password: process.env.BAIHU_ADMIN_PASSWORD
});

const cookie = require("fs").readFileSync("/tmp/baihu-cookies.txt", "utf8")
    .split("\n").find(x => x.startsWith("BHToken=")) || "";

const req = http.request({
    hostname: "127.0.0.1",
    port: process.env.BH_SERVER_PORT,
    path: "/api/v1/settings/password",
    method: "POST",
    headers: {
        "Content-Type": "application/json",
        "Content-Length": Buffer.byteLength(data),
        "Cookie": cookie
    }
}, res => {
    let body = "";
    res.on("data", chunk => body += chunk);
    res.on("end", () => {
        console.log(body);
        console.log("HTTP_STATUS:" + res.statusCode);
    });
});

req.on("error", err => {
    console.error(err);
    process.exit(1);
});
req.end(data);
'
        )

        HTTP_CODE=$(printf '%s\n' "$RESET_RESPONSE" | grep 'HTTP_STATUS:' | sed 's/HTTP_STATUS://')
        RESPONSE_BODY=$(printf '%s\n' "$RESET_RESPONSE" | grep -v 'HTTP_STATUS:')

        if [ "$HTTP_CODE" = "200" ]; then
            echo "SUCCESS: Admin password reset completed."
        else
            echo "ERROR: Password reset failed."
            echo "HTTP status: $HTTP_CODE"
            echo "$RESPONSE_BODY"
        fi

    else
        echo "ERROR: Admin login failed."
    fi
fi

# Keep Baihu running
wait "$BAIHU_PID"
