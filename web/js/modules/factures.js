/* modules/factures.js — Factures émises (commandes fourniture, dossiers voyage, locations).
   Les agents créent les factures dans l'application (bouton « Facture ») ; le numéro (EG001-06-2026)
   est donné par la base (db/factures.sql). Ici, la direction les consulte : liste par mois,
   totaux HT / TVA / TTC, et chaque facture affichable telle qu'imprimée (« Imprimer / PDF »). */
Elikya.registerModule({
  id: 'factures',
  label: 'Factures',
  group: 'Pilotage',
  async render(root){
    var store = Elikya.data, h = Elikya.h;
    var ACT = { commande:'Fourniture', dossier:'Voyage', location:'Location' };
    var mois = (function(d){ return d.getFullYear()+'-'+String(d.getMonth()+1).padStart(2,'0'); })(new Date());
    var filtre = '', factures = [], params = {};
    function esc(s){ return String(s==null?'':s).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c];}); }
    function $(s){ return root.querySelector(s); }
    function n(v){ var x = Number(v); return isFinite(x) ? x : 0; }
    function montant(v, devise){
      var s = n(v).toLocaleString('fr-FR', { minimumFractionDigits:2, maximumFractionDigits:2 }).replace(/[  ]/g, ' ');
      return devise === 'CDF' ? s+' FC' : '$ '+s;
    }
    function dateLongue(iso){
      var d = new Date(iso); if(isNaN(d)) return '';
      var j = d.toLocaleDateString('fr-FR', { weekday:'long' }), m = d.toLocaleDateString('fr-FR', { month:'long' });
      var maj = function(s){ return s.charAt(0).toUpperCase()+s.slice(1); };
      return maj(j)+', le '+String(d.getDate()).padStart(2,'0')+' '+maj(m)+' '+d.getFullYear();
    }

    root.innerHTML =
      '<div class="phead"><div><div class="eyebrow">Pilotage · Direction</div><h1 class="pf">Factures</h1>'+
        '<p>Toutes les factures faites par les agents (fourniture, voyage, location). TVA 16 % (en général comprise dans le prix).</p></div>'+
        '<div class="toolbar" style="margin:0"><input type="month" id="mois"><button class="btn" id="refreshBtn">↻</button></div></div>'+
      '<div class="row tiles-auto" id="tiles" style="margin-bottom:14px"></div>'+
      '<div class="chips" id="chips" style="margin-bottom:12px"></div>'+
      '<div class="card tight"><div class="table-wrap"><table><thead><tr><th>Numéro</th><th>Date</th><th>Client</th><th>Activité</th>'+
        '<th class="num">Total TTC</th><th></th></tr></thead><tbody id="rows">'+h.loadingRow(6)+'</tbody></table></div></div>'+
      '<div class="fact-voile hidden" id="voile"><div class="fact-boite">'+
        '<div class="fact-actions no-print"><button class="btn primary" id="imprimer" style="width:auto">Imprimer / enregistrer en PDF</button>'+
        '<button class="btn" id="fermer">Fermer</button></div><div id="papier"></div></div></div>';
    $('#mois').value = mois;
    // l'aperçu est rattaché au document (hors de la page) pour que l'impression ne montre QUE la facture
    document.querySelectorAll('body > .fact-voile').forEach(function(x){ x.remove(); });
    var voile = $('#voile'), papierEl = voile.querySelector('#papier');
    document.body.appendChild(voile);
    function fermer(){ voile.classList.add('hidden'); document.body.classList.remove('fact-ouverte'); }

    async function load(){
      var debut = new Date(mois+'-01T00:00:00'), fin = new Date(debut.getFullYear(), debut.getMonth()+1, 1);
      var r = await Promise.all([
        store.select('factures', { gte:{ cree_le: debut.toISOString() }, order:['cree_le', false], limit:2000 }),
        store.select('parametres', {})
      ]);
      if(!$('#rows')) return;
      factures = (r[0].data||[]).filter(function(f){ return new Date(f.cree_le) < fin; });
      params = {}; (r[1].data||[]).forEach(function(p){ params[p.cle] = p.valeur || ''; });
      afficher();
      if(r[0].error) h.toast(r[0].error.message);
    }

    function afficher(){
      var liste = factures.filter(function(f){ return !filtre || f.source_type === filtre; });
      var usd = liste.filter(function(f){ return f.devise !== 'CDF'; });
      var somme = function(k){ return usd.reduce(function(a, f){ return a + n(f[k]); }, 0); };
      $('#tiles').innerHTML =
        '<div class="card kpi"><div class="lab">Factures</div><div class="val tnum">'+liste.length+'</div></div>'+
        '<div class="card kpi"><div class="lab">Total hors taxe</div><div class="val tnum">'+montant(somme('sous_total'))+'</div></div>'+
        '<div class="card kpi"><div class="lab">TVA</div><div class="val tnum">'+montant(somme('tva'))+'</div></div>'+
        '<div class="card kpi"><div class="lab">Total TTC</div><div class="val tnum">'+montant(somme('total'))+'</div>'+
          (usd.length < liste.length ? '<div class="sub">+ '+(liste.length - usd.length)+' facture(s) en francs</div>' : '')+'</div>';
      $('#chips').innerHTML = [['', 'Toutes'], ['commande','Fourniture'], ['dossier','Voyage'], ['location','Location']].map(function(c){
        var k = c[0] ? factures.filter(function(f){ return f.source_type === c[0]; }).length : factures.length;
        return '<button class="chip'+(filtre === c[0] ? ' on' : '')+'" data-f="'+c[0]+'">'+c[1]+' <span>'+k+'</span></button>';
      }).join('');
      $('#rows').innerHTML = liste.length ? liste.map(function(f){
        return '<tr><td class="mono-ref">'+esc(f.numero || 'en attente')+'</td><td>'+new Date(f.cree_le).toLocaleDateString('fr-FR')+'</td>'+
          '<td>'+esc(f.client_nom)+'</td><td>'+h.pill(ACT[f.source_type]||f.source_type, 'neutral')+'</td>'+
          '<td class="num tnum"><b>'+montant(f.total, f.devise)+'</b></td>'+
          '<td style="text-align:right"><button class="btn" data-voir="'+esc(f.id)+'" style="padding:6px 12px">Voir</button></td></tr>';
      }).join('') : '<tr><td colspan="6" style="padding:22px;text-align:center;color:var(--muted)">Aucune facture ce mois-ci.</td></tr>';
    }

    // sceau d'Elikya (cadre bleu) : lignes lues dans parametres — jamais dans le code (dépôt public)
    function sceau(){
      var l = [params.adresse ? String(params.adresse).toUpperCase() : '', params.rccm ? 'RCCM: '+params.rccm : '',
        params.id_nat ? 'ID.NAT: '+params.id_nat : '', params.nie ? 'NIE: '+params.nie : (params.nif ? 'NIF: '+params.nif : '')].filter(Boolean);
      return l.length ? '<div class="fact-sceau"><b>ELIKYA</b>'+l.map(function(s){ return '<span>'+esc(s)+'</span>'; }).join('')+'</div>' : '';
    }

    function papier(f){
      var p = function(k){ return esc(params[k] || ''); };
      var lignes = (f.lignes || []).map(function(l){
        var q = n(l.quantite);
        return '<tr><td class="r">'+(q % 1 ? q : Math.round(q))+'</td><td>'+esc(l.description)+'</td><td class="c">'+esc(l.unite)+'</td>'+
          '<td class="r">'+montant(l.prix_unitaire, f.devise)+'</td><td class="r">'+montant(l.montant, f.devise)+'</td></tr>';
      }).join('');
      for(var i = (f.lignes || []).length; i < 6; i++) lignes += '<tr class="vide"><td></td><td></td><td></td><td></td><td></td></tr>';
      var taux = n(f.taux_tva);
      return '<div class="fact">'+
        '<div class="fact-tete"><div><div class="fact-logo"><img src="assets/brand/elikya-mark.svg" alt=""><b>ELIKYA <em>GROUP</em></b></div>'+
          '<div class="fact-act">· '+esc(ACT[f.source_type]||'')+' ·</div></div>'+
          '<div class="fact-coord">'+[p('ville') || 'R.D. CONGO - HAUT KATANGA - LUBUMBASHI', p('adresse'),
            params.id_nat ? 'ID. NAT.: '+p('id_nat') : '', params.rccm ? 'R.C.C.M: '+p('rccm') : '', params.nif ? 'NIF: '+p('nif') : '',
            params.email ? 'E-MAIL: '+p('email') : '', params.telephones ? 'TEL: '+p('telephones') : ''].filter(Boolean).join('<br>')+'</div></div>'+
        '<h2>FACTURE</h2>'+
        '<div class="fact-bande"><span>CLIENT: <b>'+esc(String(f.client_nom||'').toUpperCase())+'</b></span><span>FACTURE Nº: <b class="num-f">'+esc(f.numero||'')+'</b></span></div>'+
        '<div class="fact-bande"><span>Nº D\'APPEL D\'OFFRE: <b>'+esc(f.appel_offre||'')+'</b></span><span>DATE: <b>'+dateLongue(f.cree_le)+'</b></span></div>'+
        '<table class="fact-table"><thead><tr><th>QUANTITÉ</th><th>DESCRIPTION</th><th>UNITÉ</th><th>PRIX UNITAIRE</th><th>MONTANT</th></tr></thead><tbody>'+lignes+'</tbody></table>'+
        '<div class="fact-totaux"><div><span>SOUS TOTAL:</span><b>'+montant(f.sous_total, f.devise)+'</b></div>'+
          '<div><span>Taux T.V.A:</span><b>'+(taux % 1 ? taux : Math.round(taux))+'%</b></div>'+
          '<div><span>T.V.A.:</span><b>'+montant(f.tva, f.devise)+'</b></div>'+
          '<div class="fort"><span>TOTAL GÉNÉRAL</span><b>'+montant(f.total, f.devise)+'</b></div></div>'+
        '<div class="fact-signe">LA DIRECTION'+sceau()+'</div>'+
        (params.banque ? '<div class="fact-banque"><b>Détails bancaires:</b><br><b>'+p('banque')+'</b><br>Intitulé du compte: <b>'+p('compte_intitule')+
          '</b><br>Numéro de compte: <b>'+p('compte_numero')+'</b></div>' : '')+
      '</div>';
    }

    root.addEventListener('click', function(e){
      var c = e.target.closest('button[data-f]');
      if(c){ filtre = c.dataset.f; afficher(); return; }
      var v = e.target.closest('button[data-voir]');
      if(v){
        var f = factures.filter(function(x){ return String(x.id) === v.dataset.voir; })[0]; if(!f) return;
        papierEl.innerHTML = papier(f);
        voile.classList.remove('hidden');
        document.body.classList.add('fact-ouverte');
      }
    });
    voile.querySelector('#fermer').addEventListener('click', fermer);
    window.addEventListener('hashchange', fermer);
    voile.querySelector('#imprimer').addEventListener('click', function(){ window.print(); });
    $('#mois').addEventListener('change', function(){ mois = $('#mois').value || mois; load(); });
    $('#refreshBtn').addEventListener('click', load);
    await load();
  }
});
