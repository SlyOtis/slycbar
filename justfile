set dotenv-load

default:
    @just --list

build:
    swift build -c release

install: install-slycbar install-slyed

install-slycbar:
    swift run -c release slycbar install

install-slyed:
    swift run -c release slyed install

test:
    swift test

dev *args:
    swift run slycbar {{args}}

ed *args:
    swift run slyed {{args}}

deploy bump='patch':
    sbump {{bump}} --json editor/package.json@.version --push-version --auto --release
