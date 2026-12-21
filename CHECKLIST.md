# Open work – fs-server

Open items for this repo. Done = tick the line in the same commit that does the work.

- [ ] 21.12. DNS and certificates via Zentinel · All DNS sits at Hetzner; Zentinel can handle domains and certificates through Hetzner DNS and serve static files, not PHP
- [ ] 21.12. Early website on Monday · Plan for the first Monday: all programs basically runnable, the server work, the website online early even if not pretty; status not recorded
- [ ] 21.12. Mail outsourced, no mail strand on the server · Mail is outsourced; no mail strand on the server (decision needed)
- [ ] 21.12. Mediator role of fs-server · fs-server installs and connects: it reads and sets program settings from outside through the type description (ADR 0066), and connects Kanidm, Zentinel and mail (for example Stalwart) through adapters, based on provides and requires (ADR 0068)
- [ ] 21.12. Own program to set up servers through SSH only · fs-server sets up servers only with SSH access; every command is logged and becomes a reusable workflow "server setup" offered to everyone; the first run was node 1
- [ ] 21.12. Pilot: wiki online with Zentinel and Kanidm OIDC · The wiki is the pilot server program, online with Zentinel and Kanidm single sign-on (ADR 0082 added)
- [ ] 21.12. Programs go onto the server and grow · Programs go onto the server, get used and grow; sharing with others from about the next week
- [ ] 21.12. Server setup must fit a VPS, a root server or a home PC, with or without a domain · The server setup script is written for all server kinds (virtual server, root server, home PC used as server) and with or without a domain. The person runs the prepared script; it runs without AI and has a dry-run mode and a log.
- [ ] 21.12. Start from the existing system · Setups start from an existing system with SSH; no rescue system, no robot, no virtual KVM; a disk change is an optional workflow tested first in a virtual machine (decision needed)
- [ ] 21.12. Websites for three domains on second server · Rebuild the websites for freesynergy.net, helfa.org and freeplanetearth.org, served via Zentinel; the old broken site and its data may go; deletion was planned for 2026-11-16, status not recorded
- [ ] 21.12. Node1 install and hardening through workflows · Node1 is set up only through workflows; connect the repository, install servers and test joining
- [ ] 21.12. Server program: local operator command · Local command calls LocalOperator::operator_set_local (only root on the server; on single-user installs the setup makes the one person the operator; workflow server-einrichtung)
- [ ] 21.12. Server tool (Python) inventory and later place in the tool set · proposed repo: fs-server (exists, not in the repo list)
- [ ] 21.12. Third server with the wiki · A third server (Proxmox) holds the wiki and other things; the domains point to different servers.
