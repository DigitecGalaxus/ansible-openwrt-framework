# Set tags to all, if it's not defined
tags ?= all
extra_vars ?=
parallel ?= 1


check: FORCE
	ansible-playbook playbooks/openwrt/playbook.yaml -e "@.env" -i inventory/openwrt/hosts.ini --tags "$(tags)" --check --limit "$(limit)" $(extra_vars) -e "parallel=$(parallel)"

diff: FORCE
	ansible-playbook playbooks/openwrt/playbook.yaml -e "@.env" -i inventory/openwrt/hosts.ini --tags "$(tags)" --check --diff --limit "$(limit)" $(extra_vars) -e "parallel=$(parallel)"

run: FORCE
	ansible-playbook playbooks/openwrt/playbook.yaml -e "@.env" -i inventory/openwrt/hosts.ini --tags "$(tags)" --limit "$(limit)" $(extra_vars) -e "parallel=$(parallel)"

clean: FORCE
	@git clean -fXd

info: FORCE
	@ansible all --list-hosts -i inventory/openwrt/hosts.ini
	@echo "\n  Tags of the Roles and conditions (if any)"
	@grep 'role:' playbooks/openwrt/playbook.yaml | \
	sed -nE "s/.*tags: '?([^',} ]*)'?(, when: ([^}]*))?.*/\1 \3/p" | \
	sed 's/ \([^ ]\)/\t\t\twhen: \1/' | \
	sed 's/^/    /'

FORCE:
