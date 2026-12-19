SHELL := /bin/bash

.PHONY: help submodules

help:
	@echo 'make submodules  # update the official mihomo core submodule'
	@echo ''
	@echo 'The Go core and Rust helper build automatically through the setup build'
	@echo 'hook during flutter build; see .agents/commands.md.'

submodules:
	git submodule update --init --recursive
