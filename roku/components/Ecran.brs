sub init()
    for each id in ["afficheA", "afficheB", "prechargement", "fondVideo", "video", "entete", "heure", "notice", "bandeauAlertes", "texteAlertes", "bandeauMessages", "texteMessages", "message", "jumelage", "consigne", "code", "aide", "minuterieJumelage", "minuterieDiapo", "minuterieLecture", "minuterieHeure", "minuterieNotice", "finNotice", "gardeVideo"]
        m[id] = m.top.findNode(id)
    end for
    m.affichee = m.afficheA          ' affiche à l'écran ; l'autre charge la prochaine image
    m.diapos = []
    m.index = -1
    m.version = ""
    m.textes = { messages: "", alertes: "" }
    m.fichierPolice = ""
    m.polices = {}
    m.local = {}                     ' copies locales des images (cachefs:), par diapositive
    m.etatLu = false                 ' dernière liste gardée déjà relue après un démarrage sans Internet
    m.minuterieDiapo.observeField("fire", "suivante")
    m.minuterieLecture.observeField("fire", "lire")
    m.minuterieHeure.observeField("fire", "majHeure")
    m.minuterieNotice.observeField("fire", "montrerNotice")
    m.finNotice.observeField("fire", "cacherNotice")
    m.minuterieJumelage.observeField("fire", "verifierDemande")
    m.consigne.font = police(40)
    m.code.font = police(150)
    m.aide.font = police(28)
    m.video.observeField("state", "etatVideo")
    m.video.mute = true                  ' sans son, comme l'écran web (et un économiseur ne doit pas jouer de son)
    m.gardeVideo.observeField("fire", "videoBloquee")
    m.afficheA.observeField("loadStatus", "imageChargee")
    m.afficheB.observeField("loadStatus", "imageChargee")
    appliquerPolices()
    m.minuterieLecture.control = "start"
    m.minuterieHeure.control = "start"
    m.minuterieNotice.control = "start"
    afficherMessage("Chargement d'AMÉUX Flux…")
    lire()
end sub

' ---------- Liste (AMÉUX Flux, chaque minute) ----------

sub lire()
    print "[ameux] lecture de la liste"
    t = CreateObject("roSGNode", "Reseau")
    t.action = "liste"
    t.observeField("resultat", "listeRecue")
    t.control = "RUN"
    m.tacheListe = t
end sub

sub listeRecue(evt as Object)
    r = evt.getData()
    if r = invalid then return
    nombre = 0
    if r.liste <> invalid and r.liste.diapos <> invalid then nombre = r.liste.diapos.Count()
    print "[ameux] liste reçue : ok="; r.ok; " non jumelé="; r.nonJumele; " diapositives="; nombre
    if vrai(r.nonJumele)
        m.top.etat = "nonJumele"
        arreterTout()
        commencerJumelage()
        return
    end if
    if not vrai(r.ok)
        ' Flux ou Internet en panne : la dernière liste reste affichée, avec les copies des images
        if m.diapos.Count() > 0 then return
        if not m.etatLu
            m.etatLu = true
            relireEtat()
            return
        end if
        afficherMessage(messagePanne(r.code))
        return
    end if
    m.top.etat = "ok"
    m.jumelage.visible = false
    garderCopies(r.liste)
    appliquerListe(r.liste)
end sub

' ---------- Connexion de la TV : code à taper dans AMÉUX Flux ----------

sub commencerJumelage()
    m.minuterieLecture.control = "stop"
    cacherMessage()
    m.consigne.text = "Pour connecter cette TV, ouvre AMÉUX Flux :" + Chr(10) + "Annonces → Écran du salon → Connecter un écran"
    m.code.text = "…"
    m.aide.text = ""
    m.jumelage.visible = true
    demanderCode()
end sub

sub demanderCode()
    t = CreateObject("roSGNode", "Reseau")
    t.action = "demande"
    t.observeField("resultat", "codeRecu")
    t.control = "RUN"
    m.tacheCode = t
end sub

sub codeRecu(evt as Object)
    r = evt.getData()
    if r = invalid then return
    if vrai(r.ok)
        m.code.text = r.code
        m.aide.text = "Le code change toutes les 15 minutes."
    else
        m.code.text = "…"
        m.aide.text = messagePanne(r.code)
    end if
    m.minuterieJumelage.control = "start"
end sub

sub verifierDemande()
    if m.code.text = "…"
        m.minuterieJumelage.control = "stop"
        demanderCode()
        return
    end if
    t = CreateObject("roSGNode", "Reseau")
    t.action = "etatDemande"
    t.observeField("resultat", "etatDemandeRecu")
    t.control = "RUN"
    m.tacheEtatDemande = t
end sub

sub etatDemandeRecu(evt as Object)
    r = evt.getData()
    if r = invalid then return
    if vrai(r.jumele)
        m.minuterieJumelage.control = "stop"
        m.jumelage.visible = false
        afficherMessage("TV connectée !")
        m.minuterieLecture.control = "start"
        lire()
    else if vrai(r.expire)
        m.minuterieJumelage.control = "stop"
        m.code.text = "…"
        demanderCode()
    end if
end sub

' Message pour les personnes devant la TV, quand il n'y a rien d'autre à montrer.
function messagePanne(code as Dynamic) as String
    horsLigne = "La TV n'a plus accès à Internet." + Chr(10) + "Le réseau invité demande peut-être d'accepter ses conditions."
    if code = invalid then return horsLigne
    if code <= 0 then return horsLigne
    return "AMÉUX Flux ne répond pas. Nouvel essai dans une minute."
end function

sub appliquerListe(l as Object)
    if m.fichierPolice = "" and l.police <> invalid and l.police <> "" then chargerPolice(l.police)
    if l.notice <> invalid then m.notice.uri = source("notice", l.notice)
    m.textes = { messages: texte(l.messages), alertes: texte(l.alertes) }
    if l.version = m.version then return
    m.version = l.version

    idActuel = invalid
    if m.index >= 0 and m.index < m.diapos.Count() then idActuel = m.diapos[m.index].id
    m.diapos = []
    if l.diapos <> invalid then m.diapos = l.diapos
    if m.diapos.Count() = 0
        arreterTout()
        afficherMessage("Rien à l'écran pour l'instant.")
        return
    end if
    cacherMessage()

    ' Même diapositive encore là : son image est mise à jour sans recommencer son temps
    m.index = -1
    for i = 0 to m.diapos.Count() - 1
        if m.diapos[i].id = idActuel then m.index = i
    end for
    if m.index >= 0
        d = m.diapos[m.index]
        if d.sorte = "image" then afficherImage(source(d.id, d.image))
        majBas(d)
    else
        suivante()
    end if
end sub

' ---------- Copies locales des images (pendant une coupure d'Internet) ----------

' Image à afficher : la copie locale si elle existe (même un peu ancienne), sinon l'adresse.
function source(cle as String, adresse as Dynamic) as Dynamic
    if m.local[cle] <> invalid then return m.local[cle]
    return adresse
end function

sub garderCopies(l as Object)
    images = []
    if l.diapos <> invalid
        for each d in l.diapos
            if d.image <> invalid then images.push({ cle: d.id, url: d.image })
        end for
    end if
    if l.notice <> invalid then images.push({ cle: "notice", url: l.notice })
    garder = []
    for each cle in m.local
        garder.push(m.local[cle])
    end for
    t = CreateObject("roSGNode", "Reseau")
    t.action = "cache"
    t.valeur = FormatJson({ images: images, garder: garder, etat: FormatJson({ liste: l, local: m.local }) })
    t.observeField("resultat", "copiesRecues")
    t.control = "RUN"
    m.tacheCopies = t
end sub

sub copiesRecues(evt as Object)
    r = evt.getData()
    if r = invalid or not vrai(r.ok) or r.fichiers = invalid then return
    for each cle in r.fichiers
        m.local[cle] = r.fichiers[cle]
    end for
    if m.local.notice <> invalid then m.notice.uri = m.local.notice
    ' La diapositive à l'écran passe sur sa nouvelle copie (passages de la minute)
    if m.index >= 0 and m.index < m.diapos.Count()
        d = m.diapos[m.index]
        if d.sorte = "image" then afficherImage(source(d.id, d.image))
    end if
end sub

' Démarrage sans Internet : la dernière liste gardée, avec ses copies.
sub relireEtat()
    t = CreateObject("roSGNode", "Reseau")
    t.action = "lireEtat"
    t.observeField("resultat", "etatRelu")
    t.control = "RUN"
    m.tacheEtat = t
end sub

sub etatRelu(evt as Object)
    r = evt.getData()
    if r = invalid or not vrai(r.ok) or r.etat = invalid or r.etat.liste = invalid
        afficherMessage(messagePanne(0))
        return
    end if
    if r.etat.local <> invalid then m.local = r.etat.local
    appliquerListe(r.etat.liste)
end sub

function texte(v as Dynamic) as String
    if v = invalid then return ""
    return v
end function

' ---------- Diapositives ----------

function montrable(d as Object) as Boolean
    return not (m.top.economiseur and d.sorte = "video")
end function

sub suivante()
    n = m.diapos.Count()
    if n = 0 then return
    ' Économiseur : les vidéos sont sautées (Roku le ferme dès qu'une vidéo démarre)
    for essai = 1 to n
        m.index = (m.index + 1) mod n
        if montrable(m.diapos[m.index]) then exit for
    end for
    if not montrable(m.diapos[m.index])
        afficherMessage("Rien à l'écran pour l'instant.")
        return
    end if
    montrer(m.diapos[m.index])
    ' La suivante se charge déjà (sans s'afficher) : pas d'attente au changement
    prochaine = m.diapos[(m.index + 1) mod n]
    if prochaine.sorte = "image" and prochaine.image <> invalid then m.prechargement.uri = source(prochaine.id, prochaine.image)
end sub

sub montrer(d as Object)
    m.minuterieDiapo.control = "stop"
    if d.sorte = "video"
        contenu = CreateObject("roSGNode", "ContentNode")
        contenu.url = d.video
        contenu.streamFormat = "mp4"
        m.video.control = "stop"
        m.video.content = contenu
        m.fondVideo.visible = true
        m.video.visible = true
        m.entete.uri = source(d.id, d.image)
        m.entete.visible = true
        print "[ameux] vidéo : "; d.video
        m.video.control = "play"
        m.gardeVideo.control = "start"   ' pas démarrée dans 20 s : on passe à la suivante
        if d.duree_s > 0
            programmer(d.duree_s)
        else
            programmer(600)               ' « jusqu'à la fin » : 10 min au plus, comme l'écran web
        end if
    else
        arreterVideo()
        afficherImage(source(d.id, d.image))
        programmer(d.duree_s)
    end if
    if not vrai(d.notice) then cacherNotice()
    majBas(d)
    majHeure()
end sub

sub programmer(secondes as Dynamic)
    if secondes = invalid or secondes < 3 then secondes = 10
    m.minuterieDiapo.duration = secondes
    m.minuterieDiapo.control = "start"
end sub

sub etatVideo()
    etat = m.video.state
    print "[ameux] état de la vidéo : "; etat; " "; m.video.errorCode; " "; m.video.errorMsg
    if etat = "playing" then m.gardeVideo.control = "stop"
    if m.index < 0 or m.index >= m.diapos.Count() then return
    d = m.diapos[m.index]
    if d.sorte <> "video" then return
    if etat = "finished" and d.duree_s = 0 then suivante()
    if etat = "error" then suivante()   ' vidéo illisible : on passe à la suivante
end sub

sub videoBloquee()
    print "[ameux] la vidéo n'a pas démarré : suivante"
    suivante()
end sub

sub arreterVideo()
    m.gardeVideo.control = "stop"
    if m.video.visible then m.video.control = "stop"
    m.video.visible = false
    m.fondVideo.visible = false
    m.entete.visible = false
end sub

sub arreterTout()
    m.minuterieDiapo.control = "stop"
    arreterVideo()
    m.afficheA.visible = false
    m.afficheB.visible = false
    m.heure.visible = false
    m.bandeauMessages.visible = false
    m.bandeauAlertes.visible = false
    cacherNotice()
    m.index = -1
    m.version = ""
end sub

' L'image se charge dans l'affiche cachée, puis remplace celle à l'écran (jamais d'écran vide).
sub afficherImage(adresse as Dynamic)
    if adresse = invalid or adresse = "" then return
    print "[ameux] image : "; Left(adresse, 90)
    if m.affichee.uri = adresse and m.affichee.visible then return
    cachee = m.afficheA
    if m.affichee.isSameNode(m.afficheA) then cachee = m.afficheB
    m.attendue = adresse
    if cachee.uri = adresse and cachee.loadStatus = "ready"
        echanger(cachee)
    else
        cachee.uri = adresse
    end if
end sub

sub imageChargee(evt as Object)
    affiche = evt.getRoSGNode()
    print "[ameux] image chargée : "; affiche.loadStatus
    if affiche.loadStatus = "failed" and not m.affichee.visible then afficherMessage("Une image n'a pas pu être chargée. Nouvel essai à la prochaine diapositive.")
    if affiche.uri <> m.attendue then return
    if affiche.loadStatus = "ready" then echanger(affiche)
end sub

sub echanger(affiche as Object)
    cacherMessage()
    affiche.visible = true
    if not m.affichee.isSameNode(affiche) then m.affichee.visible = false
    m.affichee = affiche
end sub

' ---------- Heure, bandeaux, notice ----------

sub majHeure()
    if m.index < 0 or m.index >= m.diapos.Count() then return
    h = m.diapos[m.index].heure
    if h = invalid
        m.heure.visible = false
        return
    end if
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    minutes = dt.GetMinutes().ToStr()
    if Len(minutes) < 2 then minutes = "0" + minutes
    m.heure.text = dt.GetHours().ToStr() + " h " + minutes
    m.heure.color = couleur(h.couleur)
    m.heure.font = police(h.taille)
    m.heure.translation = [1920 - h.droite - 400, h.centreY - 30]
    m.heure.visible = true
end sub

' Bandeau d'annonces (toujours) et alertes STM (diapositives de transport), empilés en bas.
sub majBas(d as Object)
    nombre = 0
    if m.textes.messages <> ""
        if m.texteMessages.text <> m.textes.messages then m.texteMessages.text = m.textes.messages
        m.bandeauMessages.translation = [0, 1080 - 56]
        m.bandeauMessages.visible = true
        nombre = 1
    else
        m.bandeauMessages.visible = false
    end if
    if vrai(d.transport) and m.textes.alertes <> ""
        if m.texteAlertes.text <> m.textes.alertes then m.texteAlertes.text = m.textes.alertes
        m.bandeauAlertes.translation = [0, 1080 - 56 * (nombre + 1)]
        m.bandeauAlertes.visible = true
        nombre = nombre + 1
    else
        m.bandeauAlertes.visible = false
    end if
    m.notice.translation = [0, 1080 - (6 + 56 * nombre) - 34 - 130]
end sub

sub montrerNotice()
    if m.index < 0 or m.index >= m.diapos.Count() then return
    if not vrai(m.diapos[m.index].notice) or m.notice.uri = "" then return
    m.notice.visible = true
    m.finNotice.control = "start"
end sub

sub cacherNotice()
    m.notice.visible = false
end sub

sub afficherMessage(t as String)
    m.message.text = t
    m.message.font = police(34)
    m.message.visible = true
end sub

sub cacherMessage()
    m.message.visible = false
end sub

' ---------- Police (Satoshi, sinon la police de la Roku) ----------

sub chargerPolice(adresse as String)
    t = CreateObject("roSGNode", "Reseau")
    t.action = "police"
    t.valeur = adresse
    t.observeField("resultat", "policeChargee")
    t.control = "RUN"
    m.tachePolice = t
end sub

sub policeChargee(evt as Object)
    r = evt.getData()
    if r = invalid or not vrai(r.ok) then return
    m.fichierPolice = r.fichier
    m.polices = {}
    appliquerPolices()
    majHeure()
end sub

sub appliquerPolices()
    m.texteMessages.font = police(26)
    m.texteAlertes.font = police(26)
    m.message.font = police(34)
end sub

function police(taille as Integer) as Object
    cle = taille.ToStr()
    if m.polices[cle] <> invalid then return m.polices[cle]
    f = CreateObject("roSGNode", "Font")
    if m.fichierPolice <> ""
        f.uri = m.fichierPolice
    else
        f.uri = "font:BoldSystemFontFile"
    end if
    f.size = taille
    m.polices[cle] = f
    return f
end function

' « #RRGGBB » → « 0xRRGGBBFF »
function couleur(c as Dynamic) as String
    if c = invalid or Len(c) <> 7 then return "0xFFFFFFFF"
    return "0x" + Mid(c, 2) + "FF"
end function

' Vrai seulement pour le booléen true (une valeur absente donne faux, sans erreur).
function vrai(v as Dynamic) as Boolean
    if v = invalid then return false
    if type(v) <> "Boolean" and type(v) <> "roBoolean" then return false
    return v
end function
