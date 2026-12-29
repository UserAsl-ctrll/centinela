curl -s http://secure.globalsign.com/cacert/gsgccr46ovtlsca2025.crt | openssl x509 -inform der -out /tmp/i.pem; cat /etc/ssl/certs/ca-certificates.crt /tmp/i.pem > /tmp/ca.pem
curl -s -m 60 "https://wms.ngi.be/inspire/ortho/service?SERVICE=WMS&REQUEST=GetCapabilities&VERSION=1.3.0" | head -c 6000
echo; echo ======
for u in "https://ac.ngi.be/remoteclient-open/GeoBePartners-open/ATOM/e59181f0-8469-44c6-8f6c-a5e1a4af15d5-en.xml" "https://www.geo.be/api/records/e59181f0-8469-44c6-8f6c-a5e1a4af15d5" "https://www.geo.be/geonetwork/srv/api/records/e59181f0-8469-44c6-8f6c-a5e1a4af15d5/formatters/xml" "https://www.ngi.be/website/open-data/" ; do echo "## $u"; curl -sL -m 40 -o /tmp/x -w "%{http_code} %{url_effective}\n" "$u"; grep -oiE ".{0,120}(creativecommons|CC.BY|licen[cs]).{0,160}" /tmp/x | head -8; done
echo ====== calidad
for z in 18 17 16; do python3 - $z <<'P' > /tmp/u
import math,sys
z=int(sys.argv[1]);lat,lon=50.4636,4.8650
n=2**z;x=int((lon+180)/360*n);r=math.radians(lat);y=int((1-math.log(math.tan(r)+1/math.cos(r))/math.pi)/2*n);R=20037508.342789244;s=2*R/n
print(f"{x*s-R},{R-(y+1)*s},{(x+1)*s-R},{R-y*s}")
P
B="SERVICE=WMS&VERSION=1.3.0&REQUEST=GetMap&STYLES=&FORMAT=image/jpeg&CRS=EPSG:3857&WIDTH=512&HEIGHT=512&BBOX=$(cat /tmp/u)"
curl -s -m 40 -o /tmp/o/ngi$z.jpg -w "ngi $z %{http_code} %{size_download} %{time_total}\n" "https://wms.ngi.be/inspire/ortho/service?$B&LAYERS=orthoimage_coverage"
curl -s --cacert /tmp/ca.pem -m 40 -o /tmp/o/spw$z.jpg -w "spw $z %{http_code} %{size_download} %{time_total}\n" "https://geoservices.wallonie.be/arcgis/services/IMAGERIE/ORTHO_LAST/MapServer/WmsServer?$B&LAYERS=0"
done
