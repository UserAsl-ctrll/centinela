H=geoservices.wallonie.be
for h in $H wmts.geoportail.lu wms.geoportail.lu wms.ngi.be wmts.ngi.be; do echo "=== $h"; timeout 20 openssl s_client -connect $h:443 -servername $h -showcerts </dev/null >/tmp/c.txt 2>&1; grep -E "^ *[0-9]+ s:|^ *i:|Verify return|verify error" /tmp/c.txt; done
timeout 20 openssl s_client -connect $H:443 -servername $H </dev/null 2>/dev/null | openssl x509 -out /tmp/leaf.pem
openssl x509 -in /tmp/leaf.pem -noout -subject -issuer -dates -ext authorityInfoAccess
C=/tmp/leaf.pem
for i in 1 2 3; do
 u=$(openssl x509 -in $C -noout -ext authorityInfoAccess 2>/dev/null | sed -n 's/.*CA Issuers - URI://p' | head -1); [ -z "$u" ] && break
 echo "--- AIA $u"; curl -sL -m 20 "$u" -o /tmp/i$i.der; openssl x509 -inform der -in /tmp/i$i.der -out /tmp/i$i.pem 2>/dev/null || openssl pkcs7 -inform der -in /tmp/i$i.der -print_certs 2>/dev/null | sed -n '/BEGIN/,/END/p' > /tmp/i$i.pem
 openssl x509 -in /tmp/i$i.pem -noout -subject -issuer -dates -fingerprint -sha256; cat /tmp/i$i.pem; C=/tmp/i$i.pem
done
echo "verify con i1:"; openssl verify -untrusted /tmp/i1.pem /tmp/leaf.pem; cat /tmp/i1.pem /tmp/i2.pem > /tmp/i12.pem 2>/dev/null; openssl verify -untrusted /tmp/i12.pem /tmp/leaf.pem
cp /tmp/i*.pem /tmp/o/
B="BBOX=541500,6528000,541800,6528300&CRS=EPSG:3857&WIDTH=512&HEIGHT=512&FORMAT=image/jpeg&STYLES=&VERSION=1.3.0&SERVICE=WMS&REQUEST=GetMap"
t(){ curl -s -m 30 -o /tmp/x -w "%{http_code} %{content_type} %{size_download} %{time_total}s " "$1"; echo "$1" | cut -c1-140; }
for u in "https://wms.ngi.be/inspire/ortho/service?SERVICE=WMS&REQUEST=GetCapabilities" "https://wmts.ngi.be/inspire/ortho/1.0.0/WMTSCapabilities.xml" "https://wms.ngi.be/inspire/ortho/service?SERVICE=WMTS&REQUEST=GetCapabilities" ; do t "$u"; grep -oE "<Name>[^<]*|<(ows:)?Identifier>[^<]*|<(ows:)?AccessConstraints>[^<]*|<Fees>[^<]*|template=\"[^\"]*" /tmp/x | sort -u | head -30; done
t "https://wms.ngi.be/inspire/ortho/service?$B&LAYERS=orthoimage_coverage"; head -c 300 /tmp/x | strings | head -5
for h in wmts wmts1 wmts2 wmts3 wmts4; do t "https://$h.geoportail.lu/opendata/wmts/ortho_latest/GLOBAL_WEBMERCATOR_4_V3/16/33882/22458.jpeg"; done
t "https://wms.geoportail.lu/opendata/service?SERVICE=WMS&REQUEST=GetCapabilities&VERSION=1.3.0"; grep -oE "<Name>ortho[^<]*" /tmp/x | sort -u | tail -5
