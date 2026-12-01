# FactorFlow — Makefile. Run `make help` for the list.
SHELL := /bin/bash
.DEFAULT_GOAL := help

AEVUM_RPC   ?= https://rpc-test.qday.info
FORK_PORT   ?= 8555
FORK_RPC    ?= http://127.0.0.1:$(FORK_PORT)
FORK_CHAIN  := 440050

.PHONY: help install build test test-fork check fork deploy-aevum

help: ## Show this list
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  \033[36mmake %-14s\033[0m %s\n", $$1, $$2}'

install: ## Fetch Solidity libs (forge-std + OpenZeppelin, official only)
	forge install foundry-rs/forge-std --no-commit
	forge install OpenZeppelin/openzeppelin-contracts --no-commit

build: ## Compile contracts (Shanghai EVM)
	forge build

test: ## Unit tests (local, no network; fork tests need --fork-url, see test-fork)
	forge test --no-match-path 'test/fork/*' -vv

test-fork: ## Tests against real tUSD8 on a local fork of Aevum
	forge test --match-path 'test/fork/*' --fork-url $(AEVUM_RPC) -vv

check: build test ## Build + unit tests

fork: ## Local copy of Aevum testnet on 127.0.0.1:8555 (chain 440050)
	anvil --fork-url $(AEVUM_RPC) --hardfork shanghai --chain-id $(FORK_CHAIN) --port $(FORK_PORT)

deploy-aevum: ## Deploy to Aevum testnet (needs DEPLOYER_KEY env, funded via Discord /faucet)
	@test -n "$(DEPLOYER_KEY)" || (echo "DEPLOYER_KEY env required" && exit 1)
	forge script script/Deploy.s.sol --rpc-url $(AEVUM_RPC) --broadcast --legacy
