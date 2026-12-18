/* modules/demarrage.js — « Mise en route » (SUPER ADMIN uniquement, entrée cachée #demarrage, lien dans #admin).
   La liste de ce qu'il faut saisir avant de démarrer pour de vrai, chaque point avec son état :
     1. taux du franc congolais (table devises : sert à TOUTES les conversions FC → $) ;
     2. soldes réels des opérateurs mobile money (momo_comptes) ;
     3. catalogue + stock réel (produits) ;
     4. véhicules de location (vehicules) ;
     5. comptes des agents (lien vers #admin) ;
     6. coordonnées imprimées sur les factures (table parametres ; jamais dans le code : dépôt public).
   Les données de test se vident avant, avec db/nettoyage_prod.sql (voir docs/mise-en-production.md). */
Elikya.registerModule({
  id: 'demarrage',
  label: 'Mise en route',
  group: 'Système',
  hidden: true,
  superAdmin: true,
  async render(root){
    var store = Elikya.data, h = Elikya.h;
    var OPS = { airtel:'Airtel Money', orange:'Orange Money', mpesa:'M-Pesa' };
    function esc(s){ return String(s==null?'':s).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c];}); }
    function $(s){ return root.querySelector(s); }
    function nombre(v){ var n = Number(String(v||'').replace(/\s/g,'').replace(',', '.')); return isFinite(n) ? n : NaN; }
    function etat(ok, txt){ return '<span class="dem-etat '+(ok ? 'ok' : 'todo')+'">'+(ok ? '✓ ' : '')+txt+'</span>'; }
    function field(lab, inner){ return '<div class="field"><label>'+lab+'</label>'+inner+'</div>'; }

    root.innerHTML =
      '<div class="phead"><div><div class="eyebrow">Système · Super admin</div><h1 class="pf">Mise en route</h1>'+
        '<p>Tout ce qu’il faut saisir avant de démarrer pour de vrai. Faites-le après avoir vidé les données de test.</p></div>'+
        '<div class="toolbar" style="margin:0"><a class="btn" href="#admin">← Administration</a><button class="btn" id="refreshBtn">↻</button></div></div>'+
      '<div id="etapes"><span class="spin"></span></div>';

    var cdf = null, comptes = [], produits = [], vehicules = [], nbComptes = null, params = {};
    // coordonnées imprimées sur les factures (table parametres) — saisies ici, jamais dans le code (dépôt public)
    var COORD = [['raison_sociale','Nom de la société'],['ville','Pays / province / ville'],['adresse','Adresse'],
      ['id_nat','ID. NAT.'],['rccm','R.C.C.M'],['nif','NIF'],['nie','NIE (sur le sceau)'],['email','E-mail'],['telephones','Téléphones'],
      ['banque','Banque'],['compte_intitule','Intitulé du compte'],['compte_numero','Numéro de compte']];

    async function load(){
      var r = await Promise.all([
        store.select('devises', { order:['id'] }),
        store.select('momo_comptes', { order:['operateur'] }),
        store.select('produits', { order:['designation'] }),
        store.select('vehicules', { order:['marque'] }),
        store.select('users', {}),
        store.select('parametres', {})
      ]);
      if(!$('#etapes')) return;
      cdf = (r[0].data||[]).filter(function(d){ return d.code === 'CDF'; })[0] || null;
      comptes = r[1].data||[];
      produits = (r[2].data||[]).filter(function(p){ return p.actif !== false; });
      vehicules = (r[3].data||[]).filter(function(v){ return v.actif !== false; });
      params = {}; (r[5].data||[]).forEach(function(x){ params[x.cle] = x.valeur || ''; });
      var coordOk = ['adresse','email','telephones','banque','compte_numero'].every(function(k){ return String(params[k]||'').trim(); });
      nbComptes = (r[4].data||[]).filter(function(u){ return u.auth_id && u.actif !== false; }).length;
      var soldesOk = comptes.length && comptes.some(function(c){ return Number(c.solde) !== 0; });

      $('#etapes').innerHTML =
        // 1. taux
        '<div class="card dem"><div class="dem-h"><b>1</b><h3>Taux du franc congolais</h3>'+
          etat(!!cdf, cdf ? '1 $ = '+h.num(cdf.taux)+' FC' : 'devise CDF absente')+'</div>'+
          '<p class="dem-p">Sert à convertir en dollars tous les montants saisis en francs (caisse, voyage, location). À mettre à jour quand le taux change.</p>'+
          (cdf ? '<form id="tauxForm" class="dem-row"><span>1 $ =</span><input id="taux" inputmode="decimal" value="'+esc(cdf.taux)+'" required style="width:140px"><span>FC</span>'+
            '<button class="btn primary" type="submit" style="width:auto">Enregistrer le taux</button></form>' : '')+
        '</div>'+
        // 2. soldes
        '<div class="card dem"><div class="dem-h"><b>2</b><h3>Soldes de départ des opérateurs</h3>'+
          etat(soldesOk, soldesOk ? 'saisis' : 'à saisir')+'</div>'+
          '<p class="dem-p">Recopiez le solde affiché sur le téléphone de chaque opérateur. Ensuite il bouge tout seul à chaque opération.</p>'+
          '<form id="soldesForm"><div class="dem-soldes">'+comptes.map(function(c){
            var enFC = !!cdf && String(cdf.id) === String(c.devise_id);   // db/momo_fc.sql : un compte par monnaie
            return field(esc(OPS[c.operateur]||c.operateur)+(enFC ? ' (FC)' : ' (USD)'), '<input data-compte="'+c.id+'" inputmode="decimal" value="'+esc(c.solde)+'">');
          }).join('')+'</div><button class="btn primary" type="submit" style="width:auto">Enregistrer les soldes</button></form>'+
        '</div>'+
        // 3. produits
        '<div class="card dem"><div class="dem-h"><b>3</b><h3>Catalogue et stock</h3>'+
          etat(produits.length > 0, produits.length ? produits.length+' produit'+(produits.length > 1 ? 's' : '') : 'aucun produit')+'</div>'+
          '<p class="dem-p">Chaque produit vendu, avec ce qu’il y a vraiment en magasin. Le stock baissera tout seul à chaque livraison.</p>'+
          '<form id="prodForm" class="dem-form" autocomplete="off"><div class="formgrid dem-g4">'+
            field('Nom du produit','<input id="pNom" required placeholder="Tuyau PVC Ø110">')+
            field('Code','<input id="pRef" required placeholder="TUY-110">')+
            field('Prix (USD)','<input id="pPrix" inputmode="decimal" required>')+
            field('En magasin','<input id="pStock" inputmode="numeric" value="0" required>')+
          '</div><button class="btn primary" type="submit" style="width:auto">＋ Ajouter le produit</button></form>'+
          (produits.length ? '<ul class="dem-liste">'+produits.map(function(p){
            return '<li><span><b>'+esc(p.designation)+'</b> <i>'+esc(p.ref)+' · '+h.money(p.prix, 'USD')+'</i></span>'+
              '<label>En magasin <input data-stock="'+p.id+'" inputmode="numeric" value="'+esc(p.stock)+'"></label></li>';
          }).join('')+'</ul>' : '')+
        '</div>'+
        // 4. véhicules
        '<div class="card dem"><div class="dem-h"><b>4</b><h3>Véhicules de location</h3>'+
          etat(vehicules.length > 0, vehicules.length ? vehicules.length+' véhicule'+(vehicules.length > 1 ? 's' : '') : 'aucun véhicule')+'</div>'+
          '<form id="vehForm" class="dem-form" autocomplete="off"><div class="formgrid dem-g4">'+
            field('Marque et modèle','<input id="vMarque" required placeholder="Toyota Prado">')+
            field('Immatriculation','<input id="vImmat" required placeholder="1234AB01">')+
            field('Prix par jour (USD)','<input id="vTarif" inputmode="decimal" required>')+
            field('Supplément chauffeur / jour','<input id="vChauf" inputmode="decimal" value="0">')+
          '</div><button class="btn primary" type="submit" style="width:auto">＋ Ajouter le véhicule</button></form>'+
          (vehicules.length ? '<ul class="dem-liste">'+vehicules.map(function(v){
            return '<li><span><b>'+esc(v.marque)+(v.modele ? ' '+esc(v.modele) : '')+'</b> <i>'+esc(v.immatriculation)+'</i></span>'+
              '<span class="tnum">'+h.money(v.tarif_jour, 'USD')+' / jour</span></li>';
          }).join('')+'</ul>' : '')+
        '</div>'+
        // 5. comptes
        '<div class="card dem"><div class="dem-h"><b>5</b><h3>Comptes des agents</h3>'+
          etat(nbComptes > 1, nbComptes+' compte'+(nbComptes > 1 ? 's' : '')+' de connexion')+'</div>'+
          '<p class="dem-p">Un compte par agent, avec son rôle (ce qu’il voit dans l’application).</p>'+
          '<a class="btn" href="#admin">Gérer les comptes →</a>'+
        '</div>'+
        // 6. coordonnées des factures
        '<div class="card dem"><div class="dem-h"><b>6</b><h3>Coordonnées sur les factures</h3>'+
          etat(coordOk, coordOk ? 'complètes' : 'à compléter')+'</div>'+
          '<p class="dem-p">Imprimées en haut et en bas de chaque facture (adresse, numéros légaux, banque).</p>'+
          '<form id="coordForm" autocomplete="off"><div class="formgrid">'+COORD.map(function(c){
            return field(c[1], '<input data-param="'+c[0]+'" value="'+esc(params[c[0]]||'')+'">');
          }).join('')+'</div><button class="btn primary" type="submit" style="width:auto">Enregistrer les coordonnées</button></form>'+
        '</div>';
    }

    root.addEventListener('submit', async function(e){
      e.preventDefault();
      var f = e.target, btn = f.querySelector('button[type=submit]'), res;
      btn.disabled = true;
      try{
        if(f.id === 'tauxForm'){
          var t = nombre($('#taux').value);
          if(!(t > 0)){ h.toast('Indiquez le taux (ex. 2850)'); return; }
          res = await store.update('devises', cdf.id, { taux:t });
          if(res.error) return h.toast(res.error.message);
          h.toast('Taux enregistré : 1 $ = '+h.num(t)+' FC'+h.saved(res));
        } else if(f.id === 'soldesForm'){
          var ins = f.querySelectorAll('input[data-compte]');
          for(var i = 0; i < ins.length; i++){
            var v = nombre(ins[i].value);
            if(isNaN(v)) { h.toast('Solde illisible : '+ins[i].value); return; }
            res = await store.update('momo_comptes', Number(ins[i].dataset.compte), { solde:v });
            if(res.error) return h.toast(res.error.message);
          }
          h.toast('Soldes enregistrés'+h.saved(res));
        } else if(f.id === 'prodForm'){
          var ref = $('#pRef').value.trim().toUpperCase(), prix = nombre($('#pPrix').value), st = parseInt($('#pStock').value, 10);
          if(isNaN(prix) || prix < 0 || isNaN(st) || st < 0){ h.toast('Vérifiez le prix et la quantité'); return; }
          res = await store.insert('produits', { ref:ref, designation:$('#pNom').value.trim(), prix:prix, stock:st, seuil_alerte:5, unite:'pièce', categorie:'Autre' });
          if(res.error) return h.toast(res.error.code === '23505' ? 'Ce code existe déjà' : res.error.message);
          h.toast('Produit ajouté'+h.saved(res)); f.reset();
        } else if(f.id === 'coordForm'){
          var champs = f.querySelectorAll('input[data-param]');
          for(var j = 0; j < champs.length; j++){
            var cle = champs[j].dataset.param, val = champs[j].value.trim();
            if(val === String(params[cle]||'').trim()) continue;
            res = params.hasOwnProperty(cle) ? await store.update('parametres', cle, { valeur:val })
                                              : await store.insert('parametres', { cle:cle, valeur:val });
            if(res.error) return h.toast(res.error.message);
          }
          h.toast('Coordonnées enregistrées'+(res ? h.saved(res) : ' ✓'));
        } else if(f.id === 'vehForm'){
          var tj = nombre($('#vTarif').value), tc = nombre($('#vChauf').value || '0');
          if(isNaN(tj) || tj < 0 || isNaN(tc) || tc < 0){ h.toast('Vérifiez les prix'); return; }
          res = await store.insert('vehicules', { marque:$('#vMarque').value.trim(), immatriculation:$('#vImmat').value.trim().toUpperCase(),
            tarif_jour:tj, tarif_chauffeur_jour:tc, statut:'disponible' });
          if(res.error) return h.toast(res.error.code === '23505' ? 'Cette immatriculation existe déjà' : res.error.message);
          h.toast('Véhicule ajouté'+h.saved(res)); f.reset();
        }
        load();
      } finally { btn.disabled = false; }
    });

    // stock corrigé directement dans la liste (quand on quitte la case)
    root.addEventListener('change', async function(e){
      var inp = e.target.closest('input[data-stock]'); if(!inp) return;
      var st = parseInt(inp.value, 10);
      if(isNaN(st) || st < 0){ h.toast('Quantité illisible'); return; }
      var res = await store.update('produits', inp.dataset.stock, { stock:st });
      h.toast(res.error ? res.error.message : 'Stock enregistré'+h.saved(res));
    });

    $('#refreshBtn').addEventListener('click', load);
    await load();
  }
});
