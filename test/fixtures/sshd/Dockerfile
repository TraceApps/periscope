# A throwaway OpenSSH server for the key authentication test.
# Build and run:
#   docker build -t periscope-sshd test/fixtures/sshd
#   docker run -d --rm --name periscope-sshd -p 127.0.0.1:2222:22 periscope-sshd
# then: PERISCOPE_SSHD=127.0.0.1:2222 flutter test test/ssh_key_auth_test.dart
FROM alpine:3.20
RUN apk add --no-cache openssh \
 && ssh-keygen -A \
 && adduser -D -s /bin/sh periscope \
 && echo 'periscope:periscope' | chpasswd \
 && sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config \
 && sed -i 's/^#\?PubkeyAuthentication.*/PubkeyAuthentication yes/' /etc/ssh/sshd_config \
 && sed -i 's/^#\?AllowTcpForwarding.*/AllowTcpForwarding yes/' /etc/ssh/sshd_config
EXPOSE 22
CMD ["/usr/sbin/sshd", "-D", "-e"]
