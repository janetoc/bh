
#!/bin/sh

echo "SERVER_PORT=$SERVER_PORT"

# ==========================================
# 1. Download Baihu
# ==========================================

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

# ==========================================
# 2. Download and install Rclone
# ==========================================

echo "======================================"
echo "Downloading Rclone..."
echo "======================================"

RCLONE_ZIP="/tmp/rclone.zip"
RCLONE_DIR="/tmp/rclone-extract"

node <<'NODE'
const https = require('https');
const fs = require('fs');

const url = 'https://downloads.rclone.org/rclone-current-linux-amd64.zip';
const output = '/tmp/rclone.zip';

function download(url, redirects = 0) {
    if (redirects > 10) {
        console.error('Rclone: too many redirects');
        process.exit(1);
    }

    https.get(url, res => {
        if ([301, 302, 303, 307, 308].includes(res.statusCode)) {
            res.resume();
            if (!res.headers.location) {
                console.error('Rclone: redirect location missing');
                process.exit(1);
            }
            return download(new URL(res.headers.location, url).href, redirects + 1);
        }

        if (res.statusCode !== 200) {
            console.error('Rclone download failed, HTTP:', res.statusCode);
            res.resume();
            process.exit(1);
        }

        const file = fs.createWriteStream(output);
        res.pipe(file);

        file.on('finish', () => {
            file.close(() => console.log('Rclone download completed.'));
        });

        file.on('error', err => {
            console.error('Rclone file write error:', err);
            process.exit(1);
        });

        res.on('error', err => {
            console.error('Rclone download error:', err);
            process.exit(1);
        });
    }).on('error', err => {
        console.error('Rclone HTTPS error:', err);
        process.exit(1);
    });
}

download(url);
NODE

if [ ! -s "$RCLONE_ZIP" ]; then
    echo "ERROR: Rclone download failed"
    exit 1
fi

mkdir -p "$RCLONE_DIR" "$HOME/.local/bin"

# Extract Rclone using Node.js, without unzip

node <<'NODE'
const fs = require('fs');
const zlib = require('zlib');

const zip = fs.readFileSync('/tmp/rclone.zip');
const output = '/tmp/rclone-extract/rclone';

let eocd = -1;

for (let i = zip.length - 22; i >= Math.max(0, zip.length - 65557); i--) {
    if (zip.readUInt32LE(i) === 0x06054b50) {
        eocd = i;
        break;
    }
}

if (eocd < 0) {
    throw new Error('Invalid ZIP: EOCD not found');
}

const count = zip.readUInt16LE(eocd + 10);
let offset = zip.readUInt32LE(eocd + 16);
let extracted = false;

for (let i = 0; i < count; i++) {
    if (zip.readUInt32LE(offset) !== 0x02014b50) {
        throw new Error('Invalid ZIP central directory');
    }

    const method = zip.readUInt16LE(offset + 10);
    const compressedSize = zip.readUInt32LE(offset + 20);
    const nameLength = zip.readUInt16LE(offset + 28);
    const extraLength = zip.readUInt16LE(offset + 30);
    const commentLength = zip.readUInt16LE(offset + 32);
    const localOffset = zip.readUInt32LE(offset + 42);

    const name = zip.toString(
        'utf8',
        offset + 46,
        offset + 46 + nameLength
    );

    if (name.endsWith('/rclone') || name === 'rclone') {
        const localNameLength = zip.readUInt16LE(localOffset + 26);
        const localExtraLength = zip.readUInt16LE(localOffset + 28);

        const dataStart = localOffset + 30 + localNameLength + localExtraLength;
        const compressed = zip.subarray(dataStart, dataStart + compressedSize);

        let binary;

        if (method === 0) {
            binary = compressed;
        } else if (method === 8) {
            binary = zlib.inflateRawSync(compressed);
        } else {
            throw new Error('Unsupported ZIP compression: ' + method);
        }

        fs.mkdirSync('/tmp/rclone-extract', { recursive: true });
        fs.writeFileSync(output, binary);

        extracted = true;
        console.log('Rclone binary extracted successfully.');
        break;
    }

    offset += 46 + nameLength + extraLength + commentLength;
}

if (!extracted) {
    throw new Error('Rclone binary not found in ZIP');
}
NODE

if [ ! -s "$RCLONE_DIR/rclone" ]; then
    echo "ERROR: Rclone extraction failed"
    exit 1
fi

cp "$RCLONE_DIR/rclone" "$HOME/.local/bin/rclone"
chmod +x "$HOME/.local/bin/rclone"

export PATH="$HOME/.local/bin:$PATH"

rm -rf "$RCLONE_ZIP" "$RCLONE_DIR"

echo "Rclone installed successfully."
rclone version



# ==========================================
# Download and install jq
# ==========================================

echo "======================================"
echo "Downloading jq..."
echo "======================================"

mkdir -p "$HOME/.local/bin"

node <<'NODE'
const https = require('https');
const fs = require('fs');

const url = 'https://github.com/jqlang/jq/releases/latest/download/jq-linux-amd64';
const output = '/tmp/jq';

function download(url, redirects = 0) {
    if (redirects > 10) {
        console.error('jq: too many redirects');
        process.exit(1);
    }

    https.get(url, res => {
        if ([301, 302, 303, 307, 308].includes(res.statusCode)) {
            res.resume();
            if (!res.headers.location) {
                console.error('jq: redirect location missing');
                process.exit(1);
            }
            return download(new URL(res.headers.location, url).href, redirects + 1);
        }

        if (res.statusCode !== 200) {
            console.error('jq download failed, HTTP:', res.statusCode);
            res.resume();
            process.exit(1);
        }

        const file = fs.createWriteStream(output);
        res.pipe(file);

        file.on('finish', () => {
            file.close(() => {
                console.log('jq download completed.');
            });
        });

        file.on('error', err => {
            console.error('jq write error:', err);
            process.exit(1);
        });

        res.on('error', err => {
            console.error('jq download error:', err);
            process.exit(1);
        });
    }).on('error', err => {
        console.error('jq HTTPS error:', err);
        process.exit(1);
    });
}

download(url);
NODE

if [ ! -s /tmp/jq ]; then
    echo "ERROR: jq download failed"
    exit 1
fi

cp /tmp/jq "$HOME/.local/bin/jq"
chmod +x "$HOME/.local/bin/jq"
rm -f /tmp/jq

export PATH="$HOME/.local/bin:$PATH"

echo "jq installed successfully."
jq --version



# ==========================================
# 3. Configure CA certificates for Koofr
# ==========================================

echo "Installing CA certificate bundle..."

node <<'NODE'
const https = require('https');
const fs = require('fs');

const url = 'https://curl.se/ca/cacert.pem';
const output = '/tmp/cacert.pem';

function download(url, redirects = 0) {
    if (redirects > 10) {
        console.error('Too many CA download redirects');
        process.exit(1);
    }

    https.get(url, res => {
        if ([301, 302, 303, 307, 308].includes(res.statusCode)) {
            res.resume();
            if (!res.headers.location) {
                console.error('CA redirect location missing');
                process.exit(1);
            }
            return download(new URL(res.headers.location, url).href, redirects + 1);
        }

        if (res.statusCode !== 200) {
            console.error('CA download failed:', res.statusCode);
            res.resume();
            process.exit(1);
        }

        const file = fs.createWriteStream(output);
        res.pipe(file);

        file.on('finish', () => {
            file.close(() => {
                if (!fs.readFileSync(output, 'utf8').includes('BEGIN CERTIFICATE')) {
                    console.error('Invalid CA certificate bundle');
                    process.exit(1);
                }
                console.log('CA certificate bundle downloaded.');
            });
        });

        file.on('error', err => {
            console.error('CA file write error:', err);
            process.exit(1);
        });
    }).on('error', err => {
        console.error('CA HTTPS error:', err);
        process.exit(1);
    });
}

download(url);
NODE

if [ ! -s /tmp/cacert.pem ]; then
    echo "ERROR: CA certificate download failed"
    exit 1
fi

export SSL_CERT_FILE=/tmp/cacert.pem

echo "CA certificates configured."

# ==========================================
# 4. Start Baihu
# ==========================================

export BH_SERVER_HOST=0.0.0.0
export BH_SERVER_PORT="${PORT:-3000}"

echo "Starting Baihu on port: $BH_SERVER_PORT"

./baihu-linux-amd64 server > /tmp/baihu-out.log 2>&1 &
BAIHU_PID=$!

echo "Waiting for Baihu..."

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

# ==========================================
# 5. Extract initial admin password
# ==========================================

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

# ==========================================
# 6. Rclone configuration and restore
# ==========================================

echo "======================================"
echo "Configuring Rclone..."
echo "======================================"

if [ -n "$RCLONE_CONF" ]; then

    mkdir -p "$HOME/.config/rclone"

    if printf '%s' "$RCLONE_CONF" | grep -qE '^[[:space:]]*\['; then
        printf '%s\n' "$RCLONE_CONF" > "$HOME/.config/rclone/rclone.conf"
        echo "Detected original Rclone configuration"
    else
        printf '%s' "$RCLONE_CONF" | base64 -d > "$HOME/.config/rclone/rclone.conf"

        if [ $? -ne 0 ]; then
            echo "ERROR: Rclone configuration decode failed"
        fi

        echo "Detected Base64 Rclone configuration"
    fi

    echo "Checking remote backup..."

    OUTPUT=$(rclone ls "$REMOTE_FOLDER" 2>&1)
    EXIT_CODE=$?

    if [ "$EXIT_CODE" -eq 0 ]; then

        if [ -z "$OUTPUT" ]; then

            echo "初次安装"

        else

            echo "Remote backup found."

            mkdir -p /app/backup_tmp

            # Find latest backup file using original jq logic

            latest_file=$(rclone lsjson "$REMOTE_FOLDER" | jq -r 'sort_by(.ModTime) | last | .Path')

            if [ -z "$latest_file" ] || [ "$latest_file" = "null" ]; then

                echo "ERROR: Cannot find latest backup file."

            else

                echo "Latest backup: $latest_file"

                # Download backup using original Rclone logic

                if rclone copy "$REMOTE_FOLDER/$latest_file" /app/backup_tmp; then

                    RESTORE_FILE="/app/backup_tmp/$latest_file"

                    if [ -s "$RESTORE_FILE" ]; then

                        echo "Backup downloaded successfully."
                        echo "Restoring Baihu data..."

                        if ./baihu-linux-amd64 restore "$RESTORE_FILE"; then

                            echo "Baihu restore completed."

                            # Restart Baihu without PM2

                            echo "Restarting Baihu..."

                            kill "$BAIHU_PID" 2>/dev/null || true
                            wait "$BAIHU_PID" 2>/dev/null || true

                            ./baihu-linux-amd64 server > /tmp/baihu-out.log 2>&1 &
                            BAIHU_PID=$!

                            echo "Baihu restarted successfully."

                        else

                            echo "ERROR: Baihu restore failed."

                        fi

                    else

                        echo "ERROR: Downloaded backup file not found: $RESTORE_FILE"

                    fi

                else

                    echo "ERROR: Rclone backup download failed."

                fi

            fi

            rm -rf /app/backup_tmp

        fi

    else

        case "$OUTPUT" in
            *"directory not found"*)
                echo "错误：文件夹不存在"
                ;;
            *)
                echo "错误：$OUTPUT"
                ;;
        esac

    fi

else

    echo "没有检测到Rclone配置信息"

fi

echo "Rclone restore process completed."

# ==========================================
# 7. Keep Baihu running
# ==========================================

wait "$BAIHU_PID"
