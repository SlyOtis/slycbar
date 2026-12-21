set dotenv-load

default:
    @just --list

build:
    swift build -c release

install:
    swift run -c release slycbar install

test:
    swift test

dev *args:
    swift run slycbar {{args}}

deploy bump='patch':
    sbump {{bump}} --json version.json@.version --push-version --auto --release
