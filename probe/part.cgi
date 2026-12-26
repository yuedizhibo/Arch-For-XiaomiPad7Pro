#!/bin/sh
# GET /cgi-bin/part?NAME - stream one partition, name must be in partitions.txt; userdata is refused
export PATH=/bin
q=$QUERY_STRING
case $q in ''|*[!A-Za-z0-9_]*|userdata) printf 'Status: 400 Bad Request\r\n\r\n'; exit;; esac
l=$(grep "^$q " /www/partitions.txt | head -n 1); set -- $l
[ "$#" = 3 ] || { printf 'Status: 404 Not Found\r\n\r\n'; exit; }
printf 'Content-Type: application/octet-stream\r\nContent-Length: %s\r\n\r\n' "$3"; exec cat "/dev/$2"
