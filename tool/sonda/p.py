import json,re,sys,time,html,urllib.request,urllib.parse
B='https://eutils.ncbi.nlm.nih.gov/entrez/eutils/'
def get(u):
    for k in range(4):
        try: return urllib.request.urlopen(u,timeout=60).read().decode('utf8','replace')
        except Exception as e: err=e; time.sleep(3*(k+1))
    print('ERR',u[:100],err); return ''
Q='''tea tree oil tinea pedis randomized
tea tree oil furuncle OR acne randomized controlled
ajoene tinea pedis
topical antifungal treatments athlete's foot Cochrane
clove eugenol topical toothache OR benzocaine palatal pain randomized
comfrey root extract ankle sprain randomized
arnica gel ankle sprain OR hand osteoarthritis randomized
capsaicin low back pain plaster randomized
peppermint oil tension-type headache randomized
feverfew migraine Cochrane
butterbur migraine safety hepatotoxicity
willow bark low back pain systematic review
devil's claw Harpagophytum osteoarthritis systematic review
Curcuma longa osteoarthritis Cochrane 2026
Pelargonium sidoides Cochrane acute respiratory
echinacea Cochrane common cold
cranberry Cochrane prevention urinary tract infection 2023
uva ursi uncomplicated urinary tract infection randomized fosfomycin
delayed antibiotic ibuprofen uncomplicated urinary tract infection randomized
increased water intake recurrent urinary tract infection women randomized
psyllium constipation randomized
senna chronic constipation randomized 2021
prunes constipation psyllium randomized
flaxseed constipation randomized
artichoke leaf extract functional dyspepsia randomized
caraway peppermint oil functional dyspepsia meta-analysis
STW 5 functional dyspepsia randomized
alginate gastroesophageal reflux meta-analysis
ginger nausea pregnancy systematic review
bilberry fruit diarrhoea OR Vaccinium myrtillus dried
tormentil rotavirus diarrhoea children randomized
oral rehydration solution reduced osmolarity Cochrane
zinc diarrhoea children Cochrane
honey aphthous ulcer randomized
chamomile mouth ulcer OR aphthous stomatitis randomized
aloe vera aphthous stomatitis systematic review
sage throat spray sore throat randomized
marshmallow root dry cough
salt water gargle sore throat OR nasal saline irrigation common cold Cochrane
saline nasal irrigation upper respiratory Cochrane
steam inhalation common cold Cochrane
ivy leaf extract acute cough systematic review
thyme ivy acute bronchitis randomized
olive oil ear drops otitis
otitis media ear pain herbal ear drops children randomized
antibiotics acute otitis media children Cochrane
antibiotics sore throat Cochrane
antibiotics acute bronchitis Cochrane
antibiotics acute rhinosinusitis Cochrane
colloidal oatmeal atopic dermatitis randomized
calendula wound healing systematic review
honey topical superficial skin infections OR impetigo
topical honey herpes labialis
cooling burns running water 20 minutes systematic review
tap water wound cleansing Cochrane
exercise low back pain Cochrane
heat wrap low back pain Cochrane superficial
early mobilisation ankle sprain functional treatment review
exercise knee osteoarthritis Cochrane
cognitive behavioural therapy insomnia meta-analysis
valerian insomnia guideline American Academy sleep
passionflower sleep polysomnography randomized
lemon balm anxiety meta-analysis
lavender oil anxiety capsules meta-analysis
hops valerian sleep randomized
heat therapy dysmenorrhea meta-analysis
cinnamon dysmenorrhea randomized
NSAIDs dysmenorrhoea Cochrane
paracetamol ibuprofen fever children Cochrane
tepid sponging fever Cochrane
physical methods fever children tepid sponging
elderberry influenza outpatient randomized 2020
oseltamivir influenza outpatients meta-analysis 2023
Andrographis paniculata acute respiratory randomized
incision drainage abscess antibiotics randomized warm compress
chlorhexidine OR saltwater rinse after tooth extraction randomized
eucalyptus inhalation vapour common cold children randomized
aloe vera burns Cochrane
rice-based oral rehydration Cochrane'''.split('\n')
R={}
for q in Q:
    j=get(B+'esearch.fcgi?'+urllib.parse.urlencode(dict(db='pubmed',term=q,retmax=5,retmode='json',sort='relevance')))
    try: ids=json.loads(j)['esearchresult']['idlist']
    except Exception: ids=[]
    time.sleep(.4); x=get(B+'efetch.fcgi?'+urllib.parse.urlencode(dict(db='pubmed',id=','.join(ids),rettype='abstract',retmode='xml'))) if ids else ''; time.sleep(.4)
    L=[]
    for a in re.findall(r'<PubmedArticle>.*?</PubmedArticle>',x,re.S):
        g=lambda p:html.unescape(re.sub('<[^>]+>','',' '.join(re.findall(p,a,re.S))))
        L.append(dict(pmid=re.search(r'<PMID[^>]*>(\d+)',a)[1],t=g(r'<ArticleTitle.*?>(.*?)</ArticleTitle>'),j=g(r'<ISOAbbreviation>(.*?)</ISOAbbreviation>'),y=(re.search(r'<PubDate>.*?<Year>(\d+)',a,re.S) or [0,''])[1],doi=(re.search(r'<ArticleId IdType="doi">(.*?)<',a) or [0,''])[1],ret='Retracted Publication' in a,a=g(r'<AbstractText.*?>(.*?)</AbstractText>')))
    R[q]=L; print(q,len(L),flush=True)
json.dump(R,open(sys.argv[1]+'/pub2.json','w'),ensure_ascii=False)
