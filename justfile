set dotenv-load

default:
    @just --list

build:
    swift build -c release

install:
    swift run -c release slycbar install

test:
    SLYBAR_HOME={{justfile_directory()}} SLYCBAR_DIR="$(mktemp -d)" swift test

dev *args:
    swift run slycbar {{args}}

deploy bump='patch':
    sbump {{bump}} --json version.json@.version --push-version --auto --release
    bash packaging/release.sh
