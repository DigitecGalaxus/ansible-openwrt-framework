# Diffing configs

Diffing the configs is a bit more complex here. The configs on the devices themselves are generated through the commandline `uci import`. This import changes some parts of the config:

1. It removes the beginning "package <xyz>" header of the configs, which is required when doing an import
2. It removes comments
3. It adds quotes for a named config block, such as converting `config dnsmasq internal_dns` to `config dnsmasq 'internal_dns'`

## The problem

Without handling, the first two show up as changes in every diff. The third issue happens, if the config in [../templates/](../templates/) does not have single quotes in named configs. The easiest solution there is to simply add them to the template.

## Diffing via local copy

To not highlight the diffs as in the image above for every run, during an ansible diff, a local copy of the template files is created. In this copy, we process the actual template with the custom python function `prepare_uci_imported_config`, which is added as filter function in [ansible.cfg](../../../ansible.cfg).

`uci import` also rewrites the blank lines: every section is preceded by exactly one blank line, and there are none anywhere else. The diff therefore renders the processed template and passes it through `uci_section_spacing`, so blank lines left over from the Jinja `{% if %}`/`{% for %}` blocks don't show up as changes.
