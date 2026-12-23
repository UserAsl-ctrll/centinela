/// Las palabras del filtro geoestratégico, como datos.
///
/// Una línea por idea: `idea: patrón, patrón…`. Un patrón es una o varias
/// palabras seguidas; con `*` al final vale cualquier terminación. Nunca se
/// busca dentro de una palabra: «asesinato» no contiene «nato».
///
/// Todo va ya sin tildes y en minúsculas (el texto se pasa igual). Idiomas:
/// español, inglés, francés, neerlandés, alemán, ucraniano, ruso y polaco, y
/// algo de rumano.
library;

/// Países y organizaciones: el código y cómo se nombran.
const strategicPlaces = r'''
US: usa, eeuu, ee uu, estados unidos, estadounidense*, united states, american, americans, america, americain*, amerikaans*, amerika, amerikan*, amerykan*, сша, америк*, etats unis, vereinigte staaten, verenigde staten, washington, pentagon*, white house, casa blanca, maison blanche, вашингтон*
RU: belgorod*, белгород*, kursk*, курск*, bryansk*, брянск*, russia*, rusia*, ruso, rusa, rusos, rusas, russe, russes, russie, rusland*, russisch*, russland*, rosj*, rosyj*, росі*, росси*, moscow, moscu, moskau*, moskou*, moscou, moskw*, москв*, kremlin*, kreml*, кремл*, kaliningrad*, konigsberg*, krolew*, калининград*, калінінград*, gru, fsb, гру, фсб, рф, минобороны, госдума, putin*, poutine, путин*, путін*
UA: ukrain*, ucrani*, oekrain*, украин*, україн*, украї*, kyiv*, kiev*, kijow*, kiew*, киев*, києв*, київ*, odesa*, odessa*, kharkiv*, jarkov, zaporizhzhia, zaporiyia, zaporij*, запор*, одес*, харк*, zelensk*, зеленськ*, зеленск*, donbas*, donetsk*, crimea*, crimee*, krim, крим*, крым*, зсу
BY: belarus*, bielorrus*, bielorus*, belarus, wit rusland, wit russisch*, bialorus*, білорус*, белорус*, беларус*, minsk*, lukashenk*, lukaschenk*, lukaszenk*, loukachenk*, лукашенк*
PL: poland*, polish, polonia, polaco*, polaca*, pologne, polonais*, polen, polnisch*, poolse, polsk*, польщ*, польш*, польс*, warsaw, varsovia, varsovie, warschau*, warszaw*, варшав*, rzeszow*
LT: lithuan*, lituan*, litauen*, litouw*, litw*, литв*, vilnius*, vilna
LV: latvia*, leton*, letton*, lettland*, letland, lotw*, латв*, riga
EE: estoni*, eston*, estland*, естон*, эстон*, tallin*, narva*
FI: finland*, finlan*, finnland*, finnish, finnisch*, finse, фінлянд*, финлянд*, helsinki*
SE: sweden, swedish, suecia, sueco*, sueca*, suede, suedois*, zweden, zweeds*, schwed*, szwec*, szwedz*, швец*, stockholm*, gotland*
NO: norway, norwegian*, noruega*, noruego*, norvege*, norvegien*, noorwegen, noors*, norweg*, норвег*, svalbard*
DK: denmark, danish, dinamarca, danes, danesa*, danemark, danois*, denemarken, deens*, danemark*, dan*isch*, dani*, дані*, дани*, bornholm*
GL: greenland*, groenlandia, groenland*, gronland*, grenland*, гренланд*
DE: german*, aleman*, allemagne, allemand*, duitsland*, duits*, deutsch*, bundes*, niemcy, niemiec*, німеч*, герман*, немец*, berlin*, берлин*, берлін*, merz
FR: france, french, francia, frances, francesa*, franceses, francais*, frankrijk, frans, franse, frankreich*, franzos*, francj*, francusk*, франц*, paris, macron
GB: britain, british, uk, united kingdom, reino unido, britanic*, royaume uni, britannique*, brits*, britse, grossbritannien, britisch*, wielk* brytan*, brytyj*, британ*, великобрит*, london, londres, londen
ES: spain, spanish, espana, espanol*, espagne, espagnol*, spanje, spaans*, spanien, spanisch*, hiszpan*, іспан*, испан*, madrid, ceuta, melilla
PT: portug*, португал*, lisbo*
IT: italia, italy, italian*, italie*, italiano*, italien*, wlosk*, wloch*, італ*, итал*
BE: belgi*, belga, belgas, belge, belges, belgique, бельг*, brussels, brussel, bruselas*, bruxelles, flanders, flandes, flandre*, vlaanderen, vlaams*, wallon*, valonia, antwerp*, amberes, anvers, zeebrugge, ghent, liege, zaventem
NL: netherlands, dutch, paises bajos, holand*, holland*, pays bas, neerlandais*, nederland*, niederland*, niderland*, нідерланд*, нидерланд*, amsterdam*, rotterdam*, schiphol, the hague
LU: luxemb*
CH: switzerland, swiss, suiza, suizo*, suisse*, zwitser*, schweiz*, szwajcar*, швейцар*, zurich
AT: austria*, autrich*, oostenrijk*, osterreich*, австр*
HU: hungary, hungarian*, hungria, hungaro*, hongr*, hongaar*, hongarij*, ungarn, ungarisch*, wegier*, wegr*, угор*, венгр*, budapest*
SK: slovak*, eslova*, slowak*, slowac*, словац*, словак*
CZ: czech*, checa, checo*, tcheq*, tsjech*, tschech*, чех*, чес*
RO: romania*, rumani*, rumano*, roumani*, roemen*, ruman*, rumun*, румун*, румын*, spatiului aerian, bucharest*
MD: moldov*, moldav*, moldaw*, молдов*, молдав*, transnistri*
BG: bulgari*, bulgar*, болгар*, българ*
RS: serbia*, serbi*, serbe*, servie*, servisch*, сербі*, серби*, belgrad*
XK: kosov*, косов*
BA: bosnia*, bosnie*, bosnien*, bosn*, босн*
GR: greece, greek*, grecia, griego*, griega*, grece, grec, grecs, griekenland, griek*, griech*, grecj*, grec*, греці*, греци*
TR: turkey, turkish, turk*, turquia, turco*, turca*, turqu*, turc, turcs, turci*, tureck*, туреч*, турц*, ankara*
CY: cyprus, chipre, chypr*, zypern, cypr*, кіпр*, кипр*
GE: tbilisi, tiflis, грузи*, грузі*, georgien, georgiano*
AM: armeni*, вірмен*, армен*, ormian*
AZ: azerbai*, azerbaj*, aserbaid*, азербайдж*
IL: israel*, izrael*, ізраїл*, израил*, tel aviv, jerusalem*, jerusalen, idf, netanyahu
PS: gaza*, palestin*, west bank, cisjordania, cisjordanie, hamas, палестин*, газі, хамас*
LB: leban*, liban*, ліван*, ливан*, beirut*, beyrouth, hezbol*, hisbol*, hezbollah*, хезбол*
SY: syria*, siria*, sirio*, syrie*, syrien*, syri*, сирі*, сири*, damascus, damasco
IR: iran*, irani*, іран*, иран*, tehran*, teheran*, tegeran*, irgc
IQ: iraq*, irak*, ірак*, ирак*, baghdad*, bagdad*
KW: kuwait*, koweit*, koeweit*, kuwejt*, кувейт*
SA: saudi*, saoudi*, saoedi*, arabia saudi, саудів*, саудов*, riyadh
AE: emirates, emiratos, emirats, emiraten, оае, оаэ
QA: qatar*, catar*, катар*
YE: yemen*, jemen*, houthi*, huti*, huties, йемен*, хусит*, єменськ*
EG: egypt*, egipt*, egipci*, agypt*, египет*, єгип*, suez*
LY: libya*, libia*, libio*, libye*, libyen*, libi*, лівій*, ливи*
DZ: algeri*, argel*, algerie*, algerije*, алжир*
MA: morocc*, marruec*, marroqu*, maroc*, marokk*, марок*
TN: tunisi*, tunez*, tunecin*, tunesi*, туніс*, тунис*
ML: mali, malien*, malijs*, мали, малі
NE: niger, nigerien*
BF: burkina*, буркин*
NG: nigeri*, нигери*, нігері*
SD: sudan*, soudan*, soedan*, судан*
SO: somali*, сомал*
ET: ethiopi*, etiop*, ethiopie*, эфиоп*, ефіоп*
CD: congo*, kongo*, конго
RW: rwand*, ruand*
ZA: south africa*, sudafric*, afrique du sud, zuid afrika*, sudafrika*
SN: senegal*
CN: china*, chinese, chino*, chine, chinois*, chinees*, chinesisch*, chin, chiny, chinsk*, кита*, beijing, pekin*, peking*, pequin, пекин*, пекін*, xi jinping
TW: taiwan*, tajwan*, тайван*
HK: hong kong
JP: japan*, japon*, япон*, tokyo, tokio
KP: north korea*, corea del norte, norcorean*, coree du nord, nord coreen*, noord korea*, nordkorea*, korea polnocna, polnocnokorean*, кндр, північн* коре*, pyongyang, pionyang, pjongjang, kim jong
KR: south korea*, corea del sur, surcorean*, coree du sud, zuid korea*, sudkorea*, южн* коре*, seoul, seul
IN: india, indian, indians, indio*, inde, indien*, індій*, инди*, new delhi, nueva delhi
PK: pakist*, пакист*
AF: afghan*, afgan*, афган*
MM: myanmar*, birman*
PH: philippin*, filipin*
VE: venezuel*, венесуэл*, венесуел*, caracas, maduro
CU: cuba, cubano*, cubana*, kuba, kubie, куба, куби, кубе, кубу, кубі, la habana, havana
CO: colombia*, bogota, колумб*
MX: mexic*, mexiq*, meksyk*, мексик*
BR: brazil*, brasil*, bresil*, brazyl*, бразил*
AR: argentin*, аргентин*
PE: peru, peruano*, перу
CL: chile, chileno*
EC: ecuador*
CA: canad*, kanad*, канад*
AU: australi*, австрал*
PA: panama*
HT: haiti*
GY: guyan*
NATO: nato, otan, нато, navo, navos, shape, bundnisfall
EU: eu, ue, european union, union europea, union europeenne, europese unie, europaische union, unia europejska, unii europejskiej, ес, єс, евросоюз*, евро союз*, євросоюз*, european*, europeo*, europea*, europeen*, europees*, europese, europaisch*, european commission, eurozone, europa, europe, europie, europy, европ*, європ*, von der leyen
UN: onu, united nations, naciones unidas, nations unies, verenigde naties, vereinte nationen, оон, onz, security council, consejo de seguridad, conseil de securite
WHO: oms, world health organization, wereldgezondheidsorganisatie, вооз
IAEA: iaea, oiea, aiea, iaeo, магатэ, магате
G7: g7, g20, brics, opec, opep, opep*
''';

/// Lugares por los que pasa media economía o media tensión del mundo.
const strategicChokepoints = r'''
baltic: baltic*, baltico, baltique, oostzee*, ostsee*, baltyk*, baltyc*, балт*, gulf of finland, golfo de finlandia, suwalki*
blacksea: black sea, mar negro, mer noire, zwarte zee, schwarz* meer*, morz* czarn*, чорн* мор*, черн* мор*, bosphor*, bosforo
hormuz: hormuz, ormuz, ормуз*, persian gulf, golfo persico, golfe persique
redsea: red sea, mar rojo, mer rouge, rode zee, rot* meer*, morz* czerwon*, красн* мор*, червон* мор*, bab el mandeb, suez*
panama: canal de panama, panama canal
scs: south china sea, mar de china meridional, mar del sur de china, mer de chine, zuid chinese zee, sudchinesisch* meer*, южно китайск* мор*, південно китайськ* мор*, taiwan strait, estrecho de taiwan
arctic: arctic, artico, arctique, arktis*, арктик*
eastflank: eastern flank, flanco este, flanco oriental, flanc est, oostflank*, ostflanke*, wschodni* flank*, східн* фланг*, восточн* фланг*
''';

/// Ideas: lo que pasa, y lo que delata que no es asunto nuestro.
const strategicIdeas = r'''
seabed: undersea *cable*, undersea cable*, undersea power cable*, submarine cable*, subsea cable*, seabed cable*, cable* submarin*, cable* de datos, cable* sous marin*, onderzeese *kabel*, onderzeese stroomkabel*, zeekabel*, unterseekabel*, seekabel*, tiefseekabel*, kabel* podmorsk*, podmorsk* kabel*, подводн* кабел*, підводн* кабел*, cablu* submarin*
gnss: gps jam*, gps spoof*, gps interfer*, gnss, interferenc* gps, brouillage* gps, brouillage du gps, gps storing*, gps verstoring*, gps stor*, zakloc* gps, zaklocen* sygnalu gps, глушен* gps, подавлен* gps, глушін* gps, jamming, spoofing, рэб
airspace: airspace, espacio aereo, espace aerien, luchtruim*, luftraum*, przestrzen* powietrzn*, spatiului aerian, spatiul aerian, воздушн* пространств*, повітрян* прост*, warplanes, scrambl* jets, cazas rusos, avions de chasse, straaljagers, no fly zone
shadowfleet: shadow fleet*, flota fantasma, flota en la sombra, flotte fantome*, schaduwvloot*, schattenflotte*, flot* cieni*, теневой флот*, теневого флот*, тіньов* флот*
sabotage: sabotag*, sabotaje*, saboteur*, sabota*, sabotaz*, саботаж*, диверси*, диверсі*, arson plot, plot, firebomb*, dywersj*, brandanschlag*, incendio provocado, incendies volontaires, podpalen*, поджог*, підпал*
spy: spy, spies, spying, espionage, espionaje, espia*, espion*, spion*, szpieg*, szpieg*, шпион*, шпигун*, intelligence service*, servicios secretos, services secrets, geheimdienst*, geheime dienst*, inlichtingendienst*, wywiad*, sluzb* specjaln*, спецслужб*, разведк*, розвідк*, gru, fsb, foreign agent*
disinfo: disinformation*, desinformac*, desinformat*, desinformation*, dezinform*, дезинформ*, дезінформ*, election interference, injerencia*, ingerence*, einmischung*, inmenging*, hybrid warfare, guerra hibrida, hybrid*, hibrid*, гибридн*, гібридн*
mobilize: mobiliz* general, movilizacion*, moviliza*, mobilisation*, mobilization, mobilizat*, mobilmachung*, mobilisatie*, mobilizacj*, мобилизац*, мобілізац*, reservist*, reservista*, reserviste*, резервист*, резервіст*, conscription, conscript*, wehrpflicht*, dienstplicht*, service militaire, servicio militar obligatorio, llamar a filas, call up, military draft, pobor*, szkolen* wojskow*, szkoleniach wojskowych, призыв*, призов*
nucpost: nuclear arsenal*, nuclear weapon*, nuclear test*, nuclear arms, nuclear force*, nuclear warhead*, nuclear deterren*, arsenal nuclear, armas nucleares, arma nuclear, ensayo* nuclear*, fuerzas nucleares, disuasion nuclear, armes nucleaires, arme nucleaire, dissuasion nucleaire, essai* nucleaire*, kernwapen*, atomwaffe*, atomtest*, nuklearwaffe*, nukleare abschreckung, bron* jadrow*, broni jadrowej, ядерн* оруж*, ядерн* збро*, ядерн* испытан*, ядерн* випробув*, ядерн* сил*, enrich* uranium, uranium enrichment, enriquec* uranio, uranio enriquecido
drills: military exercise*, military drill*, border exercise*, naval exercise*, war games, wargames, maniobras, ejercicios militares, exercices militaires, manoeuvres militaires, militaire oefening*, manover*, militarubung*, cwiczen* wojskow*, manewry, учени*, навчання військ*, військов* навчан*
troops: troops, soldier*, soldado*, soldat*, tropas, troupes, truppen*, troepen*, brigade*, brigada*, battalion*, batallon*, brygad*, zolnierz*, wojsk*, войск*, військ*, военнослуж*, military site*, military base*, base militar, bases militares, base militaire, militaire basis, stutzpunkt*, bundeswehr*, army, ejercito*, armee, leger, armia, armii, арми*, армі*, militair*, militar*, militaire*, military, militares, военн*, military operation, operacion militar, warship*, buque* de guerra, navire* de guerre, oorlogsschip*, kriegsschiff*, okret*, fregat*, корабл*, submarine*, submarino*, navy, armada, фронт*, frontline*, front line*
arms: fighter jet*, warplane*, caza, cazas, eurofighter*, f 35*, f 16*, patriot*, air defence*, air defense*, defensa* aerea*, defense aerienne, luchtafweer*, luftabwehr*, flugabwehr*, obron* powietrzn*, ппо, пво, ballisti*, balisti*, балисти*, балісти*, weapon*, armament*, armas, armes, waffen*, wapen*, wapens, broni, zbroj*, озброєн*, збро*, оруж*, вооружен*, ammunition, munition*, municion*, munitie*, amunicj*, боеприпас*, military aid, ayuda militar, aide militaire, militaire steun, militarhilfe*, military package, paquete militar, military loan, defence budget, defense budget, defence spending, gasto* militar*, gasto en defensa, depenses militaires, verteidigungsausgaben*, defensie*, drone parts, rustung*, rakietow*, warning system*, defence plan*, plan de defense, planes de defensa
weapon: missile*, misil*, raket*, rakiet*, ракет*, бпла, drone*, dron, drony, drona*, dron*, drohne*, дрон*, беспилотн*, безпілот*, bombard*, shelling, airstrike*, air strike*, luftangriff*, luchtaanval*, frappes, nalot*, обстрел*, обстріл*, снаряд*, warhead*, bomber*, bombardero*, бомбардувальник*, бомбардировщик*, rocket*, cohete*, roquette*, artiller*
kinetic: attack*, ataque*, atacan, ataca, atacado, attaque*, aanval*, angriff*, atak*, атак*, удар*, ударил*, strike*, struck, pound*, hit, hits, alcanzad*, alcanzo, explosion*, blast*, explosie*, explozj*, wybuch*, вибух*, взрыв*, invasion*, invas*, invade*, inval, einmarsch*, вторгнен*, вторжен*, killed, clash*, combate*, combat*, gevecht*, gefecht*, combattimento*, kampfe, война, війн*, войн*, war, guerra, guerre, oorlog*, krieg*, wojn*, сбит*, збит*, влучив, fire* warning shots, warning shots, crosses demarcation line, cross demarcation line, offensive*, ofensiv*, offensiv*, наступ*
battle: combates, combats, fighting between, fighting, gevechten, kampfe, бои, боев, бої, боїв, зіткнень, столкновен*, walki, walk zbrojn*
migration: refugee*, refugiad*, refugie*, fluchtling*, vluchteling*, uchodz*, бежен*, біжен*, deport*, crisis migratoria, asylum, asilo, asile, asiel*
truce: truce*, ceasefire*, cease fire, tregua*, alto el fuego, treve*, cessez le feu, waffenruhe*, waffenstillstand*, wapenstilstand*, bestand, zawieszen* broni, rozejm*, перемир*, peace talk*, peace deal*, peace plan*, conversaciones de paz, acuerdo de paz, plan de paz, negociaciones de paz, accord de paix, pourparlers*, vredesoverleg*, vredesakkoord*, friedensgesprach*, friedensplan*, friedensabkommen*, rozmow* pokojow*, prisoner* swap, swap prisoners, prisoner exchange, canje de prisioneros, intercambio de prisioneros, обмен* пленн*, обмін* полонен*
sanction: sanction* against, sanctions, sanciones, sancion economica, sancties*, sanktion*, sankcj*, sankcyjn*, санкци*, санкці*, embargo*, blockade*, blokkade*, blockad*, bloqueo naval, asset freeze, congelar activos
diplo: ambassador*, embajador*, ambassadeur*, botschafter*, ambasador*, посол*, посл*, embassy, embassies, embajada*, ambassade*, botschaft*, ambasad*, посольств*, diplomat*, diplomatic*, diplomatie*, дипломат*, envoy*, enviado especial, emissaire*, consulate*, consulado*, consulat*, foreign minister*, ministro de exteriores, ministre des affaires etrangeres, aussenminister*, relaciones diplomaticas, relations diplomatiques
dipbreak: expel* diplomat*, expel* ambassador*, expuls* a su embajador, expuls* diplomatic*, expuls* de diplomatic*, corta relaciones, corta relaciones diplomaticas, cortan relaciones, rompe relaciones, rompen relaciones, rompt ses relations, rompt les relations, sever* ties, sever* diplomatic, recall* ambassador*, zet russische diplomaten uit, weist diplomaten aus, ausweisung*, wydal* dyplomat*, выслал* дипломат*, вислал* дипломат*
ultimatum: ultimatum*, ultimatums, ультиматум*
treaty: treaty, treaties, tratado*, traite de, traite sur, traites, verdrag*, vertrag*, traktat*, договор*, договір*, pact*, pacto*, pacte*, accord, accords, akkoord*, abkommen*, umow*, porozumien*, соглашен*, угод*, alliance, alianza*, alliantie*, bundnis*, sojusz*, союз*, security guarantee*, garantias de seguridad, garanties de securite
trade: tariff*, arancel*, aranceles, droits de douane, invoerheffing*, importheffing*, handelsoorlog*, zolle*, zoll, strafzoll*, clo, cla, celne, taryf*, пошлин*, мит*, trade war, guerra comercial, guerre commerciale, handelskrieg*, trade restriction*, trabas comerciales, restricciones comerciales, export control*, export ban*, exportverbod*, exportverbot*, exportkontroll*, exportstopp*, controles a la exportacion, restring* la exportacion, restring* exportac*, prohib* la exportacion, interdit l exportation, zakaz* eksport*, запрет* экспорт*, заборон* експорт*, rare earth*, tierras raras, terres rares, zeldzame aard*, seltene* erden, metal* ziem* rzadkich, chip making, chipmachine*, chip machines, chipmak*, semiconductor*, semiconductores, halbleiter*, halfgeleider*, chips, suspend ses achats, blocks purchases
borderclose: clos* border*, border* clos*, cierra la frontera, cierran la frontera, cierre de la frontera, cierre de fronteras, ferme sa frontiere, fermeture des frontieres, ferme ses frontieres, sluit grens*, sluit grenzen, grenzschliessung*, schliesst grenze*, schliesst die grenze, zamyka przejsc*, zamyka granic*, zamkniec* granic*, przejsc* graniczn*, закрыва* границ*, закрив* кордон*
coup: coup d etat, coup attempt*, military coup, coup, golpe de estado, golpe militar, intento de golpe, staatsgreep*, staatsstreich*, putsch*, zamach stanu, переворот*
emergency: state of emergency, martial law, estado de emergencia, estado de excepcion, ley marcial, etat d urgence, loi martiale, noodtoestand*, staat van beleg, ausnahmezustand*, kriegsrecht*, stan* wyjatkow*, stan* wojenn*, чрезвычайн* положен*, надзвичайн* стан*, военн* положен*, воєнн* стан*, curfew*, toque de queda, couvre feu, avondklok*, ausgangssperre*
cyber: cyber*, ciber*, kyber*, hack*, haker*, хакер*, кибер*, кібер*, piratage*, piratas informaticos, pirates informatiques, ransomware*, ddos, wiper*, malware*, botnet*, zero day*, 0 day*, spyware*
vuln: zero day*, 0 day*, auth* bypass, reportedly exploited, vulnerabilit* in, critical vulnerabilit*, critical flaw*, vulnerabilidad* critica*, vulnerabilite* critique*, kritieke kwetsbaarhed*, kritische schwachstelle*, sicherheitslucke*, actively exploited, exploited in attacks, patch immediately
outage: blackout*, power outage*, power cut*, apagon*, sin luz, corte de luz, cortes de luz, coupure* d electricite, coupure* de courant, panne d electricite, stroomstoring*, stroomuitval*, stromausfall*, blackout, przerw* w dostaw* pradu, brak* pradu, awari* pradu, отключен* электр*, відключен* світл*, відключен* електр*, internet outage*, internet shutdown*, corte de internet, corte* de internet, coupure d internet, internetstoring*, internetausfall*, power grid*, red electrica, reseau electrique, elektriciteitsnet*, stromnetz*, stromversorg*, siec* energetyczn*, siec* elektroenergetyczn*, energiemangel, penurie* d electricite, penurie* d energie, energietekort*, escasez de energia, energy shortage*
energysup: pipeline*, gasoduct*, oleoduct*, gazoduc*, oleoduc*, gasleiding*, pijpleiding*, gaspipeline*, rurociag*, gazociag*, газопровод*, нефтепровод*, нафтопровод*, gas supply, gas supplies, gas storage, gas reserves, suministro de gas, reservas de gas, approvisionnement en gaz, stocks de gaz, gazvoorra*, gasvoorra*, gasvoorraden*, gasspeicher*, gasversorg*, magazyn* gazu, dostaw* gazu, gaz americain, gaz russe, gas ruso, russian gas, oil supply, oil supplies, suministro de petroleo, nuclear plant*, central* nuclear*, centrale* nucleaire*, kerncentrale*, kernkraftwerk*, atomkraftwerk*, elektrown* jadrow*, атомн* электростанц*, аэс, аес, refiner*, refineri*, raffinerie*, рафинер*, нпз
infra: hospital*, hopita*, hopital*, ziekenhui*, krankenhau*, krankenhaus*, szpital*, больниц*, лікарн*, airport*, aeropuerto*, aeroport*, luchthaven*, vliegveld*, flughafen*, lotnisk*, аэропорт*, аеропорт*, port, ports, puerto, puertos, haven, havens, hafen*, porty, portow, порт, порты, порта*, railway*, rail, trains, trenes, ferrocarril*, ferroviari*, spoorweg*, treinverkeer*, bahnverkehr*, kolej*, железн* дорог*, залізниц*, air traffic, trafico aereo, trafic aerien, flights, vuelos, vols, vluchten, fluge, lotow, telecom*, telekom*, телеком*, power supplier*, stromversorger*, government service*, servicios publicos, services publics, poste, post office, bpost, pharmac*, farmaci*, аптечн*, аптек*, bank*, banco*, banque*, банк*, water supply, payment system*, drogowk*, ministry, ministerio*, ministere*, parliament*, administraciones, waterworks
paralyse: paraly*, paraliz*, sparaliz*, lahm*, stilgelegd, plat, legt, lamleg*, knock* out, knocks out, halt*, shut*, shuts down, shut down, close*, cerrado*, cierra*, a l arret, eingestellt, wstrzyman*, zamknie*, закрыт*, закрит*, приостанов*, зупинен*, не работают, не працю*, cancel* all flights, cancel* flights, cancelan vuelos, cancelan todos los vuelos, bloquea*, bloqueo, bloque, bloques, bloquean, blocked, blokk*, blockier*, collapse*, colaps*, divert*, desvi*
laborstrike: general strike, nationwide strike, huelga general, huelga nacional, greve generale, greve nationale, nationale staking, algemene staking, generalstreik*, bundesweiter streik, strajk general*, dockworker*, estibador*, havenarbeiders*, dockers, hafenarbeiter*, всеобщ* забастов*, загальн* страйк*
finance: bank run*, bank failure*, banking crisis, crisis bancaria, crise bancaire, bankencrisis, bankenkrise, kryzys bankow*, sovereign default, defaults on debt, impago de la deuda, defaut de paiement, staatsbankrott*, currency collapse*, devaluation*, devaluacion*, market crash*, stock market crash, desplome bursatil, krach boursier, beurskrach, borsencrash*, capital controls, corralito, bond yield* surge
plague: pandemi*, пандеми*, ebola*, эбола, ебола, mers, h5n1, h5n5, h7n9, bird flu, avian flu, gripe aviar, grippe aviaire, vogelgriep*, vogelgrippe*, ptasi* gryp*, птич* грипп*, пташин* грип*, cholera*, colera, marburg virus, mpox, plague, peste bubonica, polio*
outbreak: outbreak*, brote*, epidem*, эпидеми*, епідемі*, measles, sarampion, rougeole, quarantin*, cuarentena*, quarantaine*, kwarantann*, карантин*
healthsys: who, world health organization, international emergency, emergencia internacional, human to human, entre humanos, zwischen menschen, d homme a homme, van mens op mens, vigilance, medicine shortage*, escasez de medicamentos, penurie de medicaments, medicijntekort*, arzneimittelengpass*
spacewx: geomagnetic storm*, solar storm*, solar flare*, tormenta* solar*, tormenta* geomagnetic*, tempete* solaire*, orage* magnetique*, zonnestorm*, sonnensturm*, burz* sloneczn*, burz* geomagnetyczn*, солнечн* бур*, магнитн* бур*, сонячн* бур*, satellites, anti satellite, antisatelit*, asat
quake: earthquake*, terremoto*, sismo*, seisme*, aardbeving*, erdbeben*, trzesien* ziemi, землетряс*, землетрус*, tsunami*, цунами, цунамі, volcan* erupt*, erupcion volcanica, eruption volcanique, vulkaanuitbarsting*, vulkanausbruch*
disaster: flood*, inundacion*, inondation*, overstroming*, hochwasser*, uberschwemmung*, powodz*, наводнен*, повін*, hurricane*, huracan*, ouragan*, orkaan*, hurrikan*, huragan*, ураган*, typhoon*, tifon*, cyclone*, ciclon*, wildfire*, incendios forestales, feux de foret, natuurbrand*, waldbrand*, landslide*, alud, mudslide*, coulee* de boue, зсув*, оползен*, famine*, hambruna*, hongersnood*, hungersnot*, el nino
cbrn: chemical weapon*, chemical attack*, armas quimicas, ataque quimico, armes chimiques, chemische wapens, chemiewaffen*, chemische waffen, bron* chemiczn*, химическ* оруж*, хімічн* збро*, nerve agent*, agente nervioso, novichok, bioweapon*, biological weapon*, armas biologicas, toxic cloud*, nube toxica, nuage toxique, giftige wolk, giftwolke*, toxic leak, chemical leak*, fuga quimica, fuite chimique, radiation leak*, radiation level*, fuga radiactiva, radiactiv*, radioactiv*, radioactief, radioaktiv*, radioaktywn*, радиаци*, радіац*
terror: terror*, terroris*, terroryst*, террор*, терор*, islamic state, estado islamico, etat islamique, islamitische staat, islamischer staat, isis, daesh, al qaeda, al qaida, hostage*, rehen*, otage*, gijzel*, geisel*, zakladnik*, заложник*, заручник*
ship: tanker*, petrolero*, petrolier*, танкер*, merchant ship*, cargo ship*, commercial ship*, buque* mercante*, navire* marchand*, vrachtschip*, frachtschiff*, handelsschiff*, statek, statk*, galeon*, shipping, navieras, freighter*
seized: board, boarded, boards, seiz*, abordad*, abord*, arraisonn*, geenterd, geentert, zatrzyman*, задерж*, затрим*
interstate: talk*, swap*, accus*, acus*, blame*, blames, culpa*, deal, deals, agree*, acuerd*, acuerdo*, negocia*, negotiat*, negociation*, verhandl*, onderhandel*, negocjacj*, переговор*, перемовин*, dialog*, dialogue*, dialogo*, urge*, condemn*, condena a, condamn*, veroordeelt, verurteilt, reject*, rechaz*, rejett*, weist zuruck, verwerpt, odrzuc*, отверг*, відкид*, suspend*, block*, bloque*, response, respuesta, riposte, vergelding*, vergeltung*, retaliat*, odwet*, возмезд*, відплат*, wsparci*, support*, cooperat*, cooperac*, zusammenarbeit*, station*, deploy*, despli*, deploie*, stationier*, verlegt, stuurt, entsend*, развертыван*, размещен*, розміщен*, transfer*, hand over, передаст*, поверну*, поновит*, домовил*, договорил*, связывают, звинувач*, обвин*, envia*, envoie*, send*, dispatch*, exports, export, exportacion*, bar, bars, ban, bans, prohibe*, interdit*, verbiet*, zakaz*, запрет*, заборон*, linked to, tied to, order*, urgent, envoi*, buy*, purchase*, compra*, achats, plan, plans, schrumpf*, oust*, kidnap*, secuestr*, enlev*
threat: threat*, threaten*, amenaz*, menac*, dreig*, dreigt, droht*, droh*, bedroh*, groz*, zagraz*, zagroz*, угрож*, угроз*, загрож*, погроз*, warn*, advierte*, advirt*, avertit*, waarschuw*, warnt*, ostrzeg*, предупреж*, предупред*, попередж*, vow*, promete*, promet*, говорит*, says, said, dice, dicen, dit, zegt, sagt, mowi*, заявил*, заяви*, condemns, condena, urges, claims, expert*, ekspert*, prepar* operacion*, готують, готовит*
accident: accident*, averia*, averie*, panne technique, malfunction*, defekt*, wypadek*, авари*, аварі*, maintenance, mantenimiento, human error, error humano, anchor*, ancla, anclas, anker*, kotwic*, якор*
ransom: ransom*, rescate, rancon*, losegeld*, extorsi*, extortion*, выкуп*, викуп*, okup*
state: government*, gobierno*, gouvernement*, regierung*, kabinet*, kabinett*, rzad, rzadu, правительств*, уряд*, minister*, ministro*, ministra*, ministre*, министр*, міністр*, president*, presidente*, prezydent*, президент*, prime minister*, premier*, congress*, congreso*, congres, house, senate, senado, senat*, sejm*, bundestag*, parliament*, parlament*, parlement*, huis van afgevaardigden, tweede kamer, госдум*, верховн* рад*, state, estado, capital, officials, authorit*, autoridad*, autorite*
law: law, ley, loi, wet, gesetz*, ustaw*, закон*, bill, veto*, vetoe*, wetuje, wetow*, zawetow*, vote*, vota*, votes, stimmt, steunt, aprueba*, approv*, backs, przyjal*, поддержал*, підтрима*, passes
massive: massive*, masiv*, massif*, massal*, massiv*, masow*, массирован*, масов*, millions, millones, millionen, miljoenen, milion*, миллион*, мільйон*, nationwide, whole country, todo el pais, tout le pays, toute la, hele land, ganz*, calym kraju, all country, вся*, всей, всій, major, grote, grosse*, record, recor*, recordhoogte, mehreren, meerdere, several, laagste, lowest, dozens, decenas de miles, critical, critic*, krit*
''';

/// Lo que se queda fuera. `veto` manda siempre; `soft` solo si no hay un
/// hecho estratégico claro.
const strategicNoise = r'''
veto_sport: football*, soccer, futbol*, footballeur*, fussball*, voetbal*, pilk* nozn*, футбол*, basketball*, baloncesto, tennis*, tenis*, golf, rugby, cricket, boxe*, boxing, formula 1, grand prix, olympi*, olimpi*, олимп*, олімп*, world cup, mundial de, coupe de, copa, cup, liga, ligue, league, bundesliga, champions, supercopa, superkubok, суперкуб*, кубок, стадион*, стадіон*, goal, goals, gol, goles, tirs au but, penalti*, prorroga, prolongations, verlangerung, striker, delantero*, attaquant, sturmer, fichaje*, transfer window, transfermarkt, mercato, reprezentacj*, remisuj*, match nul, matchs, partido de futbol, spitzenspiel, schlagt, verslaat, derrota al, derrota a, beats, winner, coach, entrenador*, trainer, rally driver, desert race, ajax, psv, arsenal, chelsea, atletico, standard s impose, tournament*, torneo*, tournoi*, turnier*, turniej*, турнир*, турнір*, матч*, athlet*, deportist*, sportif*, sportsmen*
veto_culture: film, films, pelicula*, cine, cinema*, movie*, serie, series, drama, netflix, disney, hollywood, theatre*, teatro*, theater*, театр*, opera, concert*, concierto*, album, singer*, cantante*, chanteur*, chanteuse*, zanger*, sanger*, schlager*, piosenkar*, спевак*, певец, певиц*, actor*, actriz, acteur*, actrice*, schauspieler*, aktor*, актор*, актер*, актёр*, композитор*, compositor*, composer*, author, novel, novela*, roman, book, books, libro*, boek*, buch, биограф*, exhibition*, exposicion*, exposition, tentoonstelling*, ausstellung*, wystaw*, выставк*, виставк*, museum*, museo*, musee*, mosaic*, mosaico*, mozaik*, archaeolog*, arqueolog*, blogger*, bloguer*, блогер*, influencer*, celebrit*, famoso*, star wars, krieg der sterne, guerra de las galaxias, premiere, taquilla, box office, critics
veto_life: santa claus, papa noel, pere noel, kerstman, weihnachtsmann, father christmas, christmas party, christmas market*, weihnachtsmarkt*, mercadillo*, felicitacion*, recipe*, receta*, recette*, rezept*, przepis na, horoscop*, wellness, travel tips, viajar con, zoo, elephants, pomegranate*, chocolat*, шоколад*, turron, fashion, mode, moda, supermarket* price*, precios entre supermercados, turkey prices, how to, how a, por que las, why, comment faire, wie sie, jak przygotowac, best cities, mejores ciudades, schonsten, plus beaux, tdah, trouble* de l attention, a l ecole, school calendar, calendario escolar, dog, perro, chien, hund, office party, plant of the month, digital detox, huisdier*, animales, dieren*, lifestyle, senior*, praline*
veto_service: lottery, loteria*, lotto, loterie, лотере*, losowan*, el gordo, las noticias de, noticias de la tarde, noticias de la manana, news roundup, in brief, podcast*, newsletter, word of the day, quiz, crossword, donation*, don a, faire un don, donar a, live blog, график работы, графік роботи, godziny otwarcia, resumen de, en cinco minutos, opening hours, gosc*, graffiti
veto_history: anniversar*, aniversario, anniversaire de, jahrestag, rocznic*, юбил*, ювіл*, столітт*, сторічч*, forgotten, se cumplen, years ago, hace cincuenta anos, il y a cinquante ans, vor 50 jahren, world war ii bomb, second world war, zweiten weltkrieg*, segunda guerra mundial, seconde guerre mondiale, tweede wereldoorlog, history of, historia de, in 1972, history
soft_court: could get, faces jail, jail*, years in prison, trial, jailed, sentenced, convicted, guilty, court, divorce, tribunal*, condena por, condenad*, condamne*, proces, procesad*, parquet, prison*, gericht, celstraf*, veroordeeld*, wyrok*, skazan*, засудил*, засуди*, суд, приговор*, supremo, juicio*, steuerhinterziehung*, trafiko
soft_crime: stabb*, knife, cuchill*, apunal*, couteau, mesaanval*, steekpartij*, messer*, noz, nozem, siekier*, axe, murder*, asesinat*, asesina*, asesinan, meurtre*, moord*, mord, morder*, zabojstw*, вбивств*, убийств*, robbery, robo*, robaba*, braquage*, overval*, raububerfall*, napad*, wlamani*, грабеж*, burglar*, theft*, thieves, smuggled, contrabando, vuurwerk*, drunk driver, conductor ebrio, pijan*, bar, neighbour, vecina, vecino, drug*, droga*, narco*, juwelier*
soft_weather: weather, el tiempo, meteo*, wetter*, pogod*, погод*, дощ*, дожд*, снег*, сніг*, rain, lluvia*, pluie*, regen*, snow, nieve, neige, sneeuw*, schnee*, snieg*, fog, niebla, brouillard, mist, nebel*, mgla, mgly, eclaircies, temperatur*
soft_local: apartment*, vivienda, edificio de viviendas, wohnhaus*, wohnung*, kamienic*, flats, appartement*, car fire, coche en llamas, crane, grua, village fire, поселк*, селищ*, heridos leves, brug, snelweg*, bus drivers, buschauffeurs, conductores de autobus, roster*, parkeerregel*, parking, gasleck
soft_politics: poll, polls, encuesta*, sondage*, peiling*, umfrage*, sondaz*, опрос*, опитуван*, dimision*, dimite*, demission*, resign*, regional vote, autonomicas, opposition, oposicion, coalicion, coalitie*, koalicj*, koalition*, constitution*, constitucion*, parti, partido, partei, partij, ruling party, budget
soft_scam: personal detail*, personal data, datos personales, donnees personnelles, persoonsgegevens, users, usuarios, shoppers, accounts, phishing*, data breach*, data leak*, filtracion de datos, fuite de donnees, datalek*, datenleck*, wyciek* danych, утечк*, витік даних, password*, contrasen*, app leaks, webshop*, webwinkel*, online shop*, customers, klanten, clientes, dark web*
''';
