FROM httpd:2.4

RUN sed -i \
      -e 's/^#\(LoadModule ssl_module\)/\1/' \
      -e 's/^#\(LoadModule socache_shmcb_module\)/\1/' \
      -e 's/^#\(LoadModule rewrite_module\)/\1/' \
      -e 's/^#\(LoadModule proxy_module\)/\1/' \
      -e 's/^#\(LoadModule proxy_fcgi_module\)/\1/' \
      -e 's/^#\(LoadModule proxy_http_module\)/\1/' \
      -e 's/^#\(LoadModule proxy_wstunnel_module\)/\1/' \
      -e 's/^#\(LoadModule headers_module\)/\1/' \
      -e 's/^#\(LoadModule expires_module\)/\1/' \
      -e 's/^#ServerName .*/ServerName localhost/' \
      conf/httpd.conf \
 && echo 'Include conf/codelab.conf' >> conf/httpd.conf \
 && mkdir -p conf/sites conf/certs logs/projects

COPY codelab.conf conf/codelab.conf
COPY welcome /usr/local/apache2/htdocs/
