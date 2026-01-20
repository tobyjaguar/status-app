#!/bin/bash
#
# Local F-Droid Build Script
# Mimics the GitLab CI "fdroid build" job to verify builds locally before pushing
#
# Usage:
#   ./fdroid-local-build.sh [appid:versioncode]
#   ./fdroid-local-build.sh                              # defaults to app.status.mobile:29498842
#   ./fdroid-local-build.sh app.status.mobile:29498842 # explicit app:version
#   ./fdroid-local-build.sh --shell                      # enter interactive shell for debugging
#
# Requirements:
#   - Docker installed and running
#   - fdroiddata repo checked out (default: ./fdroiddata or specify with FDROIDDATA_PATH)
#

set -e

# Configuration
DOCKER_IMAGE="registry.gitlab.com/fdroid/fdroidserver:buildserver-trixie"
FDROIDDATA_PATH="${FDROIDDATA_PATH:-$(dirname "$0")/fdroiddata}"
DEFAULT_BUILD="app.status.mobile:29498842"
CONTAINER_NAME="fdroid-local-build-$$"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# shellcheck disable=SC2317  # Used by trap
cleanup() {
    log_info "Cleaning up container..."
    docker rm -f "$CONTAINER_NAME" 2>/dev/null || true
}

trap cleanup EXIT

show_help() {
    cat << EOF
F-Droid Local Build Script

This script mimics the GitLab CI fdroid build job to verify builds locally.

USAGE:
    $0 [OPTIONS] [appid:versioncode]

OPTIONS:
    --shell         Enter interactive shell in the build container
    --pull          Force pull the latest Docker image
    --no-cleanup    Don't remove container after build (useful for debugging)
    -h, --help      Show this help message

EXAMPLES:
    $0                                    # Build default (app.status.mobile:2026012015)
    $0 app.status.mobile:2026012015       # Build specific version
    $0 --shell                            # Interactive shell for debugging
    $0 --pull app.status.mobile:2026012015 # Force pull image before build

ENVIRONMENT VARIABLES:
    FDROIDDATA_PATH    Path to fdroiddata repo (default: ./fdroiddata)

NOTE:
    The Status app build requires ~24 hours due to Qt compilation.
    Make sure you have sufficient disk space (~100GB recommended).
EOF
}

# Parse arguments
SHELL_MODE=false
FORCE_PULL=false
NO_CLEANUP=false
BUILD_TARGET=""

while [[ $# -gt 0 ]]; do
    case $1 in
        --shell)
            SHELL_MODE=true
            shift
            ;;
        --pull)
            FORCE_PULL=true
            shift
            ;;
        --no-cleanup)
            NO_CLEANUP=true
            shift
            ;;
        -h|--help)
            show_help
            exit 0
            ;;
        -*)
            log_error "Unknown option: $1"
            show_help
            exit 1
            ;;
        *)
            BUILD_TARGET="$1"
            shift
            ;;
    esac
done

# Set default build target if not specified
BUILD_TARGET="${BUILD_TARGET:-$DEFAULT_BUILD}"

# Validate fdroiddata path
if [[ ! -d "$FDROIDDATA_PATH" ]]; then
    log_error "fdroiddata directory not found at: $FDROIDDATA_PATH"
    log_error "Set FDROIDDATA_PATH environment variable to the correct path"
    exit 1
fi

FDROIDDATA_PATH=$(cd "$FDROIDDATA_PATH" && pwd)
log_info "Using fdroiddata at: $FDROIDDATA_PATH"

# Check if metadata file exists for the app
APPID="${BUILD_TARGET%:*}"
if [[ ! -f "$FDROIDDATA_PATH/metadata/${APPID}.yml" ]]; then
    log_error "Metadata file not found: $FDROIDDATA_PATH/metadata/${APPID}.yml"
    exit 1
fi

log_info "Build target: $BUILD_TARGET"

# Pull docker image if needed
if $FORCE_PULL || ! docker image inspect "$DOCKER_IMAGE" &>/dev/null; then
    log_info "Pulling Docker image: $DOCKER_IMAGE"
    docker pull "$DOCKER_IMAGE"
fi

# Create build script that runs inside container
# This mimics the CI job's setup and build process
BUILD_SCRIPT=$(cat << 'INNEREOF'
#!/bin/bash
set -ex

# Variables from CI environment
export home_vagrant=/home/vagrant
export ANDROID_HOME=/opt/android-sdk
export CI_PROJECT_DIR=/fdroiddata

cd /fdroiddata
chown -R $(whoami) .

# Create necessary directories
for d in logs tmp unsigned $home_vagrant/.android $home_vagrant/.gradle $home_vagrant/metadata $home_vagrant/build; do
    test -d $d || mkdir -p $d
    chown -R vagrant $d 2>/dev/null || true
done

# Set up fdroidserver from master
export fdroidserver=/opt/fdroidserver
rm -rf $fdroidserver
mkdir -p $fdroidserver
echo "Fetching fdroidserver from master..."
git ls-remote https://gitlab.com/fdroid/fdroidserver.git master
curl --silent https://gitlab.com/fdroid/fdroidserver/-/archive/master/fdroidserver-master.tar.gz \
    | tar -xz --directory=$fdroidserver --strip-components=1

export PATH="$fdroidserver:$PATH"
export PYTHONPATH="$fdroidserver:$fdroidserver/examples"
export PYTHONUNBUFFERED=true

# Update SDK tools if needed
apt-get update
apt-get -y dist-upgrade
sdkmanager "platform-tools" "build-tools;31.0.0"

# Get gradlew-fdroid
if [[ -d $home_vagrant/gradlew-fdroid ]]; then
    git -C $home_vagrant/gradlew-fdroid pull || true
else
    git clone https://gitlab.com/niccokunzmann/gradlew-fdroid.git $home_vagrant/gradlew-fdroid || true
fi

# Set up test keystore (for signing)
export keystorepass='r9aquRHYoI8+dYz6jKrLntQ5/NJNASFBacJh7Jv2BlI='
export keypass='r9aquRHYoI8+dYz6jKrLntQ5/NJNASFBacJh7Jv2BlI='
export keystore=$fdroidserver/tests/keystore.jks

# Create ciarang alias from sova if it doesn't exist
keytool -changealias -alias sova -destalias ciarang \
    -keystore $keystore -storepass:env keystorepass -keypass:env keypass 2>/dev/null || true

# Set up git config
curl --silent 'https://gitlab.com/fdroid/fdroid-bootstrap-buildserver/-/raw/master/roles/production_hardening/files/gitconfig' >> /root/.gitconfig

# Set up links
ln -sf $home_vagrant/.gradle /fdroiddata/.gradle 2>/dev/null || true
ln -sf /fdroiddata/tmp $home_vagrant/tmp 2>/dev/null || true
ln -sf /fdroiddata/srclibs $home_vagrant/srclibs 2>/dev/null || true

# Increase inotify limit if possible
sysctl fs.inotify.max_user_watches=524288 2>/dev/null || true

export GRADLE_USER_HOME=$home_vagrant/.gradle

# Install Java 21 (required for Status app)
apt-get install -y sudo openjdk-21-jdk-headless
update-alternatives --set java /usr/lib/jvm/java-21-openjdk-amd64/bin/java || true

# Set up fdroid command with vagrant user
export fdroid="sudo --preserve-env --user vagrant \
    env PATH=$fdroidserver:$PATH \
    env PYTHONPATH=$fdroidserver:$fdroidserver/examples \
    env PYTHONUNBUFFERED=true \
    env TERM=$TERM \
    env HOME=$home_vagrant \
    fdroid"

# Copy metadata to vagrant home
appid=${BUILD_TARGET%:*}
cp -R /fdroiddata/build $home_vagrant/build 2>/dev/null || mkdir -p $home_vagrant/build
[[ -d /fdroiddata/metadata/$appid ]] && cp -R /fdroiddata/metadata/$appid $home_vagrant/metadata/
cp -R /fdroiddata/metadata/$appid.yml $home_vagrant/metadata/
chown -R vagrant $home_vagrant /fdroiddata

# Switch to vagrant home and set up links
pushd $home_vagrant
ln -sf /fdroiddata $home_vagrant/fdroiddata
ln -sf /root/.gitconfig $home_vagrant/.gitconfig 2>/dev/null || true

echo ""
echo "=========================================="
echo "Fetching source libraries..."
echo "=========================================="
$fdroid fetchsrclibs $BUILD_TARGET --verbose

rm -f $home_vagrant/fdroiddata $home_vagrant/.gitconfig

echo ""
echo "=========================================="
echo "Starting build: $BUILD_TARGET"
echo "=========================================="
# Run the actual build (unset CI to prevent CI-specific behaviors)
(unset CI; $fdroid build --verbose --test --refresh-scanner --on-server --no-tarball $BUILD_TARGET)

popd

echo ""
echo "=========================================="
echo "Build completed successfully!"
echo "=========================================="
echo "Output files are in:"
echo "  - /fdroiddata/tmp/"
echo "  - /fdroiddata/unsigned/"
ls -la /fdroiddata/tmp/*.apk 2>/dev/null || echo "  (no APK files found in tmp/)"
ls -la /fdroiddata/unsigned/*.apk 2>/dev/null || echo "  (no APK files found in unsigned/)"
INNEREOF
)

# Interactive shell mode
if $SHELL_MODE; then
    log_info "Starting interactive shell in build container..."
    log_info "fdroiddata is mounted at /fdroiddata"
    log_info "Run the build manually with: fdroid build --verbose app.status.mobile:2026012015"

    docker run -it --rm \
        --name "$CONTAINER_NAME" \
        -v "$FDROIDDATA_PATH:/fdroiddata" \
        -e "BUILD_TARGET=$BUILD_TARGET" \
        -w /fdroiddata \
        "$DOCKER_IMAGE" \
        /bin/bash
    exit 0
fi

# Run the build
log_info "Starting F-Droid build container..."
log_info "This may take a very long time (hours) for complex builds like Status app"
log_info "Container name: $CONTAINER_NAME"

if $NO_CLEANUP; then
    trap - EXIT
fi

# Pipe build script directly to bash via stdin (avoids file mounting issues)
echo "$BUILD_SCRIPT" | docker run -i \
    --name "$CONTAINER_NAME" \
    -v "$FDROIDDATA_PATH:/fdroiddata" \
    -e "BUILD_TARGET=$BUILD_TARGET" \
    -w /fdroiddata \
    "$DOCKER_IMAGE" \
    /bin/bash -s

BUILD_EXIT_CODE=$?

if [[ $BUILD_EXIT_CODE -eq 0 ]]; then
    log_info "Build completed successfully!"
    log_info "Check $FDROIDDATA_PATH/tmp/ for output files"
else
    log_error "Build failed with exit code: $BUILD_EXIT_CODE"
    if $NO_CLEANUP; then
        log_info "Container preserved for debugging: $CONTAINER_NAME"
        log_info "Attach with: docker exec -it $CONTAINER_NAME /bin/bash"
    fi
fi

exit $BUILD_EXIT_CODE
