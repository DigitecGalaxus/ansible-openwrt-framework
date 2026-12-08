import re

def prepare_uci_imported_config(content):
    filtered_lines = []

    for line in content.splitlines():
        if not line.strip().startswith('#') and not line.strip().startswith('package'):
            # Remove comments from the line
            line = re.sub(r'#.*$', '', line)
            line = line.rstrip()
            filtered_lines.append(line)

    # Remove trailing empty lines
    while filtered_lines and filtered_lines[-1] == '':
        filtered_lines.pop()

    # UCI files end with content + newline + blank line (two newlines total)
    return "\n".join(filtered_lines) + "\n\n"

def uci_section_spacing(content):
    # uci writes exactly one blank line before every section and none elsewhere,
    # so blank lines left over from the Jinja control blocks must not show up in a diff
    spaced_lines = []

    for line in content.splitlines():
        if line.strip() == '':
            continue
        if line.startswith('config '):
            spaced_lines.append('')
        spaced_lines.append(line)

    return "\n".join(spaced_lines) + "\n\n"

class FilterModule(object):
    def filters(self):
        return {
            'prepare_uci_imported_config': prepare_uci_imported_config,
            'uci_section_spacing': uci_section_spacing
        }
