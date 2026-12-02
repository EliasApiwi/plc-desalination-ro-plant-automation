PYTHON ?= python3
IEC2C  ?= iec2c
IEC2C_LIB ?= /usr/local/lib/iec61131

.PHONY: all check compile test lint clean

all: check

check: compile test

compile:
	IEC2C=$(IEC2C) IEC2C_LIB=$(IEC2C_LIB) ./scripts/compile_st.sh

test:
	$(PYTHON) -m pytest -q tests

lint:
	-$(PYTHON) -m ruff check src tests

clean:
	rm -rf build .pytest_cache __pycache__ tests/__pycache__
