#!/bin/bash

# ============================================================
# GITEA BUILD & RUN AUTOMATION SCRIPT
# Amazon Linux 2023 / RHEL-based systems
# ============================================================

set -e

# -----------------------------
# Configuration
# -----------------------------

GITEA_REPO="https://github.com/go-gitea/gitea.git"
PROJECT_NAME="source"
PORT=3000

REQUIRED_GO_MINOR=26
REQUIRED_NODE_MAJOR=22

# -----------------------------
# Colors / Functions
# -----------------------------

info() {
    echo "[INFO] $1"
}

success() {
    echo "[SUCCESS] $1"
}

warning() {
    echo "[WARNING] $1"
}

error() {
    echo "[ERROR] $1"
    exit 1
}

# ============================================================
# 1. Detect user
# ============================================================

if [ "$(id -u)" -eq 0 ]; then

    info "Script is running as root."

    # Find the normal EC2 user
    if id ec2-user >/dev/null 2>&1; then
        RUN_USER="ec2-user"
    else
        RUN_USER=$(awk -F: '$3 >= 1000 && $3 < 65534 {print $1; exit}' /etc/passwd)

        if [ -z "$RUN_USER" ]; then
            error "Could not find a normal non-root user."
        fi
    fi

else

    RUN_USER="$(whoami)"

    if [ "$RUN_USER" = "root" ]; then
        error "Please run the script as a normal user or with sudo."
    fi

fi

USER_HOME=$(eval echo "~$RUN_USER")

PROJECT_DIR="$USER_HOME/$PROJECT_NAME"

info "Running Gitea as user: $RUN_USER"
info "Project directory: $PROJECT_DIR"

# ============================================================
# 2. Detect package manager
# ============================================================

if command -v dnf >/dev/null 2>&1; then
    PACKAGE_MANAGER="dnf"
elif command -v yum >/dev/null 2>&1; then
    PACKAGE_MANAGER="yum"
else
    error "dnf/yum package manager not found."
fi

success "Package manager detected: $PACKAGE_MANAGER"

# ============================================================
# 3. Install basic dependencies
# ============================================================

info "Checking required dependencies..."

REQUIRED_PACKAGES=(
    git
    make
    gcc
    curl
    tar
    gzip
)

for package in "${REQUIRED_PACKAGES[@]}"; do

    if command -v "$package" >/dev/null 2>&1; then
        success "$package is installed."
    else

        warning "$package is missing. Installing..."

        if [ "$(id -u)" -eq 0 ]; then
            "$PACKAGE_MANAGER" install -y "$package"
        else
            sudo "$PACKAGE_MANAGER" install -y "$package"
        fi

        success "$package installed."

    fi

done

# ============================================================
# 4. Check Git
# ============================================================

info "Checking Git..."

git --version

# ============================================================
# 5. Install / Upgrade Go
# ============================================================

info "Checking Go version..."

GO_REQUIRED=false

if command -v go >/dev/null 2>&1; then

    GO_VERSION=$(go version | grep -oE 'go[0-9]+\.[0-9]+' | head -1)

    GO_MINOR=$(echo "$GO_VERSION" | sed 's/go//' | cut -d. -f2)

    info "Installed Go version: $GO_VERSION"

    if [ "$GO_MINOR" -ge "$REQUIRED_GO_MINOR" ]; then
        GO_REQUIRED=true
        success "Go version is supported."
    else
        warning "Go version is older than required."
    fi

else

    warning "Go is not installed."

fi

if [ "$GO_REQUIRED" = false ]; then

    info "Installing Go 1.26..."

    ARCH=$(uname -m)

    case "$ARCH" in

        x86_64)
            GO_ARCH="amd64"
            ;;

        aarch64)
            GO_ARCH="arm64"
            ;;

        *)
            error "Unsupported architecture: $ARCH"
            ;;

    esac

    GO_VERSION="1.26.0"
    GO_FILE="go${GO_VERSION}.linux-${GO_ARCH}.tar.gz"

    curl -fL \
        "https://go.dev/dl/${GO_FILE}" \
        -o "/tmp/${GO_FILE}"

    if [ "$(id -u)" -eq 0 ]; then

        rm -rf /usr/local/go

        tar -C /usr/local \
            -xzf "/tmp/${GO_FILE}"

    else

        sudo rm -rf /usr/local/go

        sudo tar -C /usr/local \
            -xzf "/tmp/${GO_FILE}"

    fi

    rm -f "/tmp/${GO_FILE}"

    export PATH="/usr/local/go/bin:$PATH"

    success "Go 1.26 installed."

fi

export PATH="/usr/local/go/bin:$PATH"

if ! command -v go >/dev/null 2>&1; then
    error "Go installation failed."
fi

go version

# ============================================================
# 6. Install / Upgrade Node.js
# ============================================================

info "Checking Node.js..."

NODE_REQUIRED=false

if command -v node >/dev/null 2>&1; then

    NODE_VERSION=$(node --version)

    NODE_MAJOR=$(echo "$NODE_VERSION" | sed 's/v//' | cut -d. -f1)

    info "Installed Node.js version: $NODE_VERSION"

    if [ "$NODE_MAJOR" -ge "$REQUIRED_NODE_MAJOR" ]; then
        NODE_REQUIRED=true
        success "Node.js version is supported."
    else
        warning "Node.js version is older than required."
    fi

else

    warning "Node.js is not installed."

fi

if [ "$NODE_REQUIRED" = false ]; then

    info "Installing Node.js 22..."

    curl -fsSL \
        https://rpm.nodesource.com/setup_22.x \
        | bash -

    "$PACKAGE_MANAGER" install -y nodejs

    success "Node.js 22 installed."

fi

# ============================================================
# 7. Check npm
# ============================================================

if command -v npm >/dev/null 2>&1; then

    success "npm is installed."

else

    warning "npm is missing."

    "$PACKAGE_MANAGER" install -y nodejs

fi

# ============================================================
# 8. Install pnpm
# ============================================================

info "Checking pnpm..."

if command -v pnpm >/dev/null 2>&1; then

    success "pnpm is installed."

else

    warning "pnpm is missing. Installing..."

    npm install -g pnpm

    success "pnpm installed."

fi

# ============================================================
# 9. Display dependency versions
# ============================================================

echo
echo "============================================================"
echo "              DEPENDENCY VERSIONS"
echo "============================================================"

git --version
go version
node --version
npm --version
pnpm --version
make --version | head -1
gcc --version | head -1
curl --version | head -1

echo "============================================================"
echo

# ============================================================
# 10. Create project directory
# ============================================================

if [ ! -d "$USER_HOME" ]; then
    error "User home directory does not exist: $USER_HOME"
fi

# ============================================================
# 11. Clone Gitea source
# ============================================================

if [ -d "$PROJECT_DIR/.git" ]; then

    success "Gitea source already exists."

else

    if [ -e "$PROJECT_DIR" ]; then
        error "$PROJECT_DIR exists but is not a Git repository."
    fi

    info "Cloning Gitea source..."

    if [ "$(id -u)" -eq 0 ]; then

        sudo -u "$RUN_USER" \
            git clone "$GITEA_REPO" "$PROJECT_DIR"

    else

        git clone "$GITEA_REPO" "$PROJECT_DIR"

    fi

    success "Gitea source cloned."

fi

# ============================================================
# 12. Fix ownership
# ============================================================

info "Setting project ownership..."

if [ "$(id -u)" -eq 0 ]; then

    chown -R "$RUN_USER:$RUN_USER" "$PROJECT_DIR"

fi

success "Project ownership configured."

# ============================================================
# 13. Verify Gitea project
# ============================================================

info "Verifying Gitea project..."

if [ ! -f "$PROJECT_DIR/go.mod" ]; then
    error "go.mod not found. Invalid Gitea source directory."
fi

if [ ! -f "$PROJECT_DIR/Makefile" ]; then
    error "Makefile not found. Invalid Gitea source directory."
fi

success "Valid Gitea source directory verified."

# ============================================================
# 14. Build Gitea
# ============================================================

info "Building Gitea from source..."

cd "$PROJECT_DIR"

if [ "$(id -u)" -eq 0 ]; then

    sudo -u "$RUN_USER" \
        env PATH="$PATH" \
        bash -c "
            cd '$PROJECT_DIR'
            TAGS='bindata sqlite sqlite_unlock_notify' make build
        "

else

    TAGS="bindata sqlite sqlite_unlock_notify" make build

fi

success "Gitea build completed."

# ============================================================
# 15. Verify Gitea binary
# ============================================================

if [ ! -x "$PROJECT_DIR/gitea" ]; then

    error "Gitea binary was not created."

fi

success "Gitea binary verified."

ls -lh "$PROJECT_DIR/gitea"

# ============================================================
# 16. Check port 3000
# ============================================================

info "Checking port $PORT..."

if command -v ss >/dev/null 2>&1; then

    if ss -ltn | grep -q ":$PORT "; then

        warning "Port $PORT is already in use."

        info "Checking existing process..."

        ss -ltnp | grep ":$PORT " || true

        error "Cannot start Gitea because port $PORT is already in use."

    fi

else

    warning "ss command not available. Skipping port pre-check."

fi

success "Port $PORT is available."

# ============================================================
# 17. Start Gitea
# ============================================================

echo
echo "============================================================"
echo "              STARTING GITEA"
echo "============================================================"
echo

info "Starting Gitea as user: $RUN_USER"

cd "$PROJECT_DIR"

if [ "$(id -u)" -eq 0 ]; then

    sudo -u "$RUN_USER" \
        env HOME="$USER_HOME" \
        PATH="$PATH" \
        bash -c "cd '$PROJECT_DIR' && exec ./gitea web"

else

    ./gitea web

fi
