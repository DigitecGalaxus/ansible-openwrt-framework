# openwrt/config

Writes the UCI configs of an OpenWRT gateway from [templates/](templates/) and loads them with `uci import`. How the configs are diffed: [tasks/README.md](tasks/README.md).

## Access between networks

Every entry in `networks` becomes its own firewall zone. A zone may forward traffic within itself, and to `wan` unless its firewall file restricts `internet_access`. Traffic from another network, or from other sites and the cloud over Tailscale, is dropped unless the destination network allows it in its firewall file.

### Firewall files

Each network that accepts connections from other networks or over Tailscale, or whose internet access is restricted, has one variable `firewall_<network alias>`. It lives in its own file, `firewall/<network alias>.yaml` in the gateway's vars folder: `inventory/openwrt/host_vars/<host>/firewall/` for a single gateway, `inventory/openwrt/group_vars/<group>/firewall/` for all gateways of a group. The rest of a gateway's or group's variables stay in `main.yaml` next to it. Ansible loads every file in these folders, so a host and its group could both define `firewall_<network>`; the host's then replaces the group's entirely. A network without a variable accepts nothing from other networks or over Tailscale and has full internet access.

```yaml
# inventory/openwrt/group_vars/gw-xy-ha/firewall/office.yaml
firewall_office:
  internet_access: true         # optional: true (default), false, or a list of rules, see below
  inbound_rules:
    - sources:
        - tailscale             # other sites, cloud and remote access, filtered by the Headscale ACL
    - sources:
        - office
      protocol: tcp             # optional: all (default), tcp, udp, icmp, or a list such as [tcp, udp]
      destination_ports:        # optional, needs protocol tcp and/or udp; ranges as "8000-8080"
        - "443"
    - sources:
        - tailscale
      source_addresses:         # optional, IPv4 addresses or CIDRs the connection must come from
        - 10.0.38.0/24
      protocol: udp
      destination_ports:
        - "161"
    - name: Allow syslog to log server  # optional, name of the fw4 rule; default <source>-to-<network>
      sources:
        - "*"                   # any zone: all networks, tailscale and wan
      destination_addresses:    # optional, IPv4 addresses or CIDRs in this network the connection must go to
        - 192.168.10.7
      protocol: [tcp, udp]
      destination_ports:
        - "514"
    - name: Allow from internal (logged)
      sources:                  # networks of the same gateway that may open connections into office
        - internal
      logging: true             # optional, see below; logged rules go last
```

`internet_access` decides what the network may open towards `wan`. `true` allows everything, `false` nothing, and a list allows only what its rules match; such a rule takes `name` (default `<network>-to-wan`), `protocol`, `destination_ports` and `destination_addresses`, but no `sources` and no `logging` (`wan` has two interfaces, so the interface match for logging does not work). A management network, for example, that may only reach NTP servers on the internet:

```yaml
# inventory/openwrt/group_vars/gw-xy-ha/firewall/MGMT.yaml
firewall_MGMT:
  internet_access:
    - name: Allow NTP for switches
      protocol: [tcp, udp]
      destination_ports:
        - "123"
```

A source is another network of the same gateway, `tailscale`, or `"*"` on its own for any zone. Tailscale carries the other sites, cloud subnets and remote access; which of them may reach a network is decided by the Headscale ACL. A plain `tailscale` entry lets in everything the ACL lets through; to narrow it down on the gateway, replace it with rules that set `source_addresses`, `protocol` or `destination_ports`, because rules only ever add access. A network with `routes_advertised: true` must have at least one inbound rule with source `tailscale` (the role checks for it). The opposite direction, from a network to Tailscale, still comes from `routes_advertised: true`.

A rule allows one direction only: replies to an allowed connection always pass, because fw4 accepts established traffic before it evaluates zones and rules, but for connections in both directions each of the two networks lists the other. The role checks the variables before it writes the config (the `Validate ...` tasks for firewall files and variables, inbound and internet access rules and advertised networks in [../pretasks/tasks/main.yaml](../pretasks/tasks/main.yaml), which runs before any change): each file in a `firewall/` folder of the gateway or its groups defines exactly one variable, `firewall_<file name>`, so two files cannot define the same network; every network with `routes_advertised: true` has an inbound rule from `tailscale`, the variable name after `firewall_` and every source must be a network of the gateway (or `tailscale`, or `"*"` alone and without logging, as a source), a variable holds only `inbound_rules` and `internet_access`, ports need `tcp` or `udp`, and `source_addresses` and `destination_addresses` must be IPv4 addresses or CIDRs.

[templates/firewall_config.j2](templates/firewall_config.j2) writes one `config rule` per source and per internet access rule, named `name` (default `<source>-to-<network>`, `<network>-to-wan`), with `target 'ACCEPT'` and the given protocol, ports and addresses (`src_ip`, `dest_ip`). A rule without restrictions is equivalent to the `config forwarding` it replaced: fw4 writes both as a jump to the destination zone's accept chain, only a forwarding sits after all of the zone's rules and a rule at its place in the file.

ICMP follows the other rules on its own: for every network an inbound rule lets in, whatever its protocol and ports, the template also writes a rule `<source>-to-<network> ICMP` that accepts ICMP from that network, with the same `source_addresses` and `destination_addresses` as the inbound rule (identical ones once). A network that may reach one port of another can therefore also ping it, without a rule of its own for ICMP. These rules come before the network's inbound rules, so ICMP is not logged by a logged rule. Sources `tailscale` and `"*"` get no ICMP rule.

Blocks, redirects, ipsets and extra zones stay in `additional_firewall_config`. The template writes the inbound rules from networks and `tailscale` and the internet access rules at the end of `/etc/config/firewall`, below `additional_firewall_config`. fw4 evaluates a zone's rules in file order and its forwardings after all rules, so a blocking rule in `additional_firewall_config` wins over an inbound rule below it; written above it, the ACCEPT rule would win and open what the block closes.

Rules with source `"*"` go the other way, above `additional_firewall_config`. fw4 evaluates them in its global forward chain, before any zone, in file order, so a rule with source `"*"` must come before a block with `src '*'` it makes an exception to, such as an `Allow SNMP from monitoring` rule before a `Deny SNMP` block.

A `config rule` with `logging` also sets `device '<interface>.<vlan>'` of the network with `direction 'out'`. fw4 does not match a `dest` zone in the rule itself but in the `accept_to_<dest>` chain the ACCEPT jumps to, and the log-only rule (below) copies only the rule's own matches; without the interface match it would log every new connection leaving the source network, to any destination, under this rule's name. The match is the same interface the zone consists of, so it allows exactly what the zone did, including networks routed behind it. Without logging the rule leaves the match out, as the zone already checks it.

## Logging traffic between networks

To see which connections use an inbound rule, set `logging: true` on it, optionally with `log_limit` (default `1/minute`):

```yaml
inbound_rules:
  - sources:
      - internal
    logging: true
    log_limit: 10/minute
```

The rule then gets fw4's `log 'fw-sample <source>-to-<network>: '` and `log_limit` options. fw4 puts a log-only rule with `limit rate <log_limit>` in front of the ACCEPT rule, so the limit throttles only the log lines, never the traffic. Because established traffic is accepted earlier, a log line is the first packet of a new connection. Switching logging on or off restarts the firewall on the next run.

The template writes the rules in the order of the file, and the first ACCEPT a packet matches ends its evaluation. Put specific rules (ports, addresses) above a logged rule, so the connections they allow are accepted there and do not show up in the log; a specific rule below a logged rule with the same source never sees a packet.

- **Rate:** `log_limit` is the sustained rate, `<count>/<second|minute|hour|day>`. fw4 sets no burst, so nftables' default of 5 applies: after a quiet period up to 5 lines arrive at once. fw4 offers no option to change the burst.
- **Coverage:** the limit is shared by all clients, and the first new connection in each interval is the one logged. With the default of 1/minute the log shows a sample of who connects where, not every connection.

### Where the log lines go

The kernel writes the lines to the system log. Read them on the gateway with:

```text
logread | grep fw-sample
```

A line carries the rule name followed by the packet's headers in the kernel's netfilter log format, for example (addresses and ports made up):

```text
Mon Nov 30 14:02:11 2026 kern.info kernel: [123456.789012] fw-sample internal-to-server: IN=eth2.42 OUT=eth2.44 MAC=… SRC=10.0.40.17 DST=10.0.33.10 LEN=60 TOS=0x00 PREC=0x00 TTL=63 ID=6059 DF PROTO=TCP SPT=34495 DPT=443 WINDOW=64240 RES=0x00 SYN URGP=0
```

| Field | Meaning |
|---|---|
| `IN=` / `OUT=` | Interface the packet arrived on and leaves through (`eth2.<vlan>` for a network) |
| `SRC=` / `DST=` | Source and destination address |
| `PROTO=` | `TCP`, `UDP`, `ICMP`, … |
| `SPT=` / `DPT=` | Source and destination port (TCP and UDP) |
| `SYN`, `ACK`, … | TCP flags; a new connection shows `SYN` |
| `TYPE=` / `CODE=` | ICMP type and code, in place of the ports |
| `MAC=` | Destination MAC, source MAC and EtherType of the incoming frame |
| `LEN`, `TOS`, `PREC`, `TTL`, `ID`, `DF` | IP header fields |
