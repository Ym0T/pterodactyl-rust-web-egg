#!/bin/bash
# Rust Web Egg Installation Script
apt update
apt install -y curl git wget

cd /mnt/server

# Add VERSION file
wget -q -O - https://api.tavuru.de/version/Ym0T/pterodactyl-rust-web-egg | grep -o '"version":"[^"]*"' | cut -d'"' -f4 | head -1 > /mnt/server/VERSION

# Clone the default repository into a temporary directory
echo "[Git] Cloning default repository"
git clone https://github.com/Ym0T/pterodactyl-rust-web-egg /mnt/server/gtemp > /dev/null 2>&1 || { echo "[Git] Error: Default repository clone failed."; exit 21; }

# Copy necessary files
cp -r /mnt/server/gtemp/modules /mnt/server
cp /mnt/server/gtemp/start-modules.sh /mnt/server
cp /mnt/server/gtemp/LICENSE /mnt/server
chmod +x /mnt/server/start-modules.sh
find /mnt/server/modules -type f -name "*.sh" -exec chmod +x {} \;

# Remove temp directory
rm -rf /mnt/server/gtemp

# Create necessary directories
mkdir -p logs tmp data bin app

# Clone or update the user repository if GIT_REPO is set
if [ -z "${GIT_REPO}" ]; then
    echo "[Git] GIT_REPO is not set, skipping."
else
    GIT_BRANCH="${GIT_BRANCH:-}"
    GIT_URL="${GIT_REPO}"

    # Never wait for a username/password: fail immediately instead of hanging the installer
    export GIT_TERMINAL_PROMPT=0
    export GIT_ASKPASS=/bin/true
    export GCM_INTERACTIVE=never

    # Run a git command, show its output in the panel with the access token masked
    git_run() {
        local out rc
        out=$(timeout 300 git "$@" 2>&1); rc=$?
        [ -n "${ACCESS_TOKEN}" ] && out=${out//"${ACCESS_TOKEN}"/***}
        [ -n "${out}" ] && echo "${out}"
        if [ "${rc}" -eq 124 ]; then echo "[Git] Error: git timed out after 300 seconds."; fi
        return "${rc}"
    }

    # Without credentials and .git, so different spellings of the same repo match
    plain_url() { echo "$1" | sed -E 's|^(https?://)[^@/]*@|\1|; s|/$||; s|\.git$||'; }

    if [ -n "${USERNAME}" ] && [ -n "${ACCESS_TOKEN}" ]; then
        echo "[Git] Using authenticated Git access."
        GIT_URL="https://${USERNAME}:${ACCESS_TOKEN}@$(plain_url "${GIT_REPO}" | sed -E 's|^https?://||')"
    else
        echo "[Git] Using anonymous Git access."
    fi

    # A clone that was aborted earlier can leave an unusable app/.git behind, remove it
    if [ -d /mnt/server/app/.git ] && ! git -C /mnt/server/app rev-parse --verify -q HEAD > /dev/null 2>&1; then
        echo "[Git] Found an incomplete checkout in app/ (aborted clone), cleaning it up"
        find /mnt/server/app -mindepth 1 -delete
    fi

    if [ -d /mnt/server/app/.git ]; then
        # Reinstall: update the existing checkout instead of deleting it
        cd /mnt/server/app || exit 1
        ORIGIN=$(git config --get remote.origin.url)
        if [ "$(plain_url "${ORIGIN}")" != "$(plain_url "${GIT_REPO}")" ]; then
            echo "[Git] Error: app/ contains a different repository, leaving it untouched."
            exit 13
        fi
        git remote set-url origin "${GIT_URL}"
        if [ -n "${GIT_BRANCH}" ]; then
            echo "[Git] Updating branch '${GIT_BRANCH}' in app/"
            git_run fetch --prune origin "${GIT_BRANCH}" || { echo "[Git] Error: git fetch failed for branch '${GIT_BRANCH}'."; exit 12; }
            git checkout "${GIT_BRANCH}" > /dev/null 2>&1 || git checkout -b "${GIT_BRANCH}" "origin/${GIT_BRANCH}" > /dev/null 2>&1 || { echo "[Git] Error: git checkout '${GIT_BRANCH}' failed."; exit 12; }
            git_run pull --ff-only origin "${GIT_BRANCH}" || { echo "[Git] Error: git pull failed for branch '${GIT_BRANCH}'."; exit 12; }
        else
            echo "[Git] Updating app/"
            git_run pull --ff-only || { echo "[Git] Error: git pull failed."; exit 12; }
        fi
        cd /mnt/server
    elif [ -d /mnt/server/app ] && [ -n "$(ls -A /mnt/server/app)" ]; then
        echo "[Git] Error: app/ contains files but no Git repository, leaving it untouched."
        exit 11
    else
        echo "[Git] Cloning user repository into app/"
        rm -rf /mnt/server/app_clone_tmp
        if [ -n "${GIT_BRANCH}" ]; then
            git_run clone --branch "${GIT_BRANCH}" --single-branch "${GIT_URL}" /mnt/server/app_clone_tmp || { rm -rf /mnt/server/app_clone_tmp; echo "[Git] Error: git clone failed (branch '${GIT_BRANCH}'). For private repositories check GIT_REPO, USERNAME and ACCESS_TOKEN."; exit 14; }
        else
            git_run clone "${GIT_URL}" /mnt/server/app_clone_tmp || { rm -rf /mnt/server/app_clone_tmp; echo "[Git] Error: git clone failed. For private repositories check GIT_REPO, USERNAME and ACCESS_TOKEN."; exit 14; }
        fi
        # Only a complete clone ends up in app/
        mkdir -p /mnt/server/app && cp -a /mnt/server/app_clone_tmp/. /mnt/server/app/ && rm -rf /mnt/server/app_clone_tmp || { echo "[Git] Error: moving the clone into app/ failed."; exit 14; }
    fi
fi

echo "[DONE] Installation complete!"