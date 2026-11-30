# Ansible control node in a container, so the deploy runs the same from Windows (Git Bash),
# macOS or Linux without installing Ansible. Built and used by ../scripts/deploy-sn.sh.
FROM python:3.13-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends openssh-client tar \
 && rm -rf /var/lib/apt/lists/*

# The "ansible" package brings ansible-core plus community.general / ansible.posix.
RUN pip install --no-cache-dir "ansible>=11,<14"

WORKDIR /projects/nexinx-devops/ansible-sn
