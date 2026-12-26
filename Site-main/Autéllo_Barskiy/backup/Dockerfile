FROM postgres:16-alpine

COPY backup.sh /usr/local/bin/backup.sh
RUN chmod 0755 /usr/local/bin/backup.sh

CMD ["/usr/local/bin/backup.sh"]
