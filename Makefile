SHELL := /bin/bash
VENV  ?= $(CURDIR)/.venv
export PYTHON := $(VENV)/bin/python
LOCAL_IMAGE := ci-lab/checksum-api:local

.DEFAULT_GOAL := help
help:        ## list targets
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

venv:        ## create the virtualenv used by the gates
	python3 -m venv $(VENV) && $(VENV)/bin/pip install -q -r app/requirements-dev.txt

test:        ## the app's gating tests (quarantined tests excluded)
	cd app && $(PYTHON) -m pytest -m "not quarantine" --cov=src --cov-fail-under=80 -q
gates:       ## every gate a pull request must pass, on the real repository
	./scripts/gates.sh lint
	./scripts/gates.sh dockerfile
	./scripts/gates.sh workflows
	./scripts/gates.sh quarantine
	./scripts/gates.sh sast
	./scripts/gates.sh secrets
	./scripts/gates.sh deps
	./scripts/gates.sh config
	$(MAKE) test
build:       ## build the image locally
	docker build -t $(LOCAL_IMAGE) app
image-gates: build ## build, scan the image, write the SBOM
	./scripts/gates.sh scan-image $(LOCAL_IMAGE)
	./scripts/gates.sh sbom $(LOCAL_IMAGE) $(CURDIR)/sbom.cdx.json
prove:       ## inject one defect at a time and prove the matching gate catches it
	./scripts/prove-gates.sh
selftest:    ## tests of the pipeline's own scripts, registry outage, signing mechanics
	$(PYTHON) -m pytest scripts/tests -q
	./scripts/tests/push_retry_test.sh
	SBOM_FILE=$(CURDIR)/sbom.cdx.json SRC_IMAGE=$(LOCAL_IMAGE) ./scripts/tests/sign_verify_test.sh
verify:      ## verify a published image: make verify IMAGE=ghcr.io/avsk-net/checksum-api@sha256:...
	./scripts/verify-image.sh $(IMAGE)
clean:
	rm -rf .venv sbom.cdx.json app/.pytest_cache app/.coverage .ruff_cache

.PHONY: help venv test gates build image-gates prove selftest verify clean
