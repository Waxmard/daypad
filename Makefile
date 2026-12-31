.DEFAULT_GOAL := help

.PHONY: help test ios mac

help:
	@echo "test   run the unit and UI tests in the iPhone simulator"
	@echo "ios    build, install and launch on DEVICE (set DEVICE and TEAM in ios/local.mk)"
	@echo "mac    build, install and open Daypad.app, and install the pad command (set TEAM in ios/local.mk)"

test:
	$(MAKE) -C ios test

ios:
	$(MAKE) -C ios install

mac:
	$(MAKE) -C ios mac
