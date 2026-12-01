' Appels à AMÉUX Flux, hors de l'affichage. Actions : « demande » (code à afficher pour connecter la TV),
' « etatDemande » (le code a-t-il été entré dans Flux ?), « liste », « police » (valeur = adresse),
' « cache » (copies des images), « lireEtat ». Le jeton reçu est gardé dans la mémoire de l'économiseur
' (section « ameux »), qui ne s'efface pas au redémarrage de la TV ; il n'est jamais affiché.

sub init()
    m.top.functionName = "executer"
end sub

sub executer()
    action = m.top.action
    if action = "demande"
        m.top.resultat = demande()
    else if action = "etatDemande"
        m.top.resultat = etatDemande()
    else if action = "liste"
        m.top.resultat = liste()
    else if action = "police"
        m.top.resultat = police(m.top.valeur)
    else if action = "cache"
        m.top.resultat = garderImages(ParseJson(m.top.valeur))
    else if action = "lireEtat"
        m.top.resultat = lireEtat()
    end if
end sub

function memoire() as Object
    return CreateObject("roRegistrySection", "ameux")
end function

function lireJeton() as String
    reg = memoire()
    if reg.Exists("jeton") then return reg.Read("jeton")
    return ""
end function

sub garderJeton(jeton as String)
    reg = memoire()
    reg.Write("jeton", jeton)
    reg.Delete("demande")
    reg.Flush()
end sub

sub oublierJeton()
    reg = memoire()
    reg.Delete("jeton")
    reg.Flush()
end sub

function nouvelleRequete(adresse as String) as Object
    u = CreateObject("roUrlTransfer")
    u.SetUrl(adresse)
    u.SetCertificatesFile("common:/certs/ca-bundle.crt")
    u.InitClientCertificates()
    u.EnableEncodings(true)
    u.RetainBodyOnError(true)
    port = CreateObject("roMessagePort")
    u.SetMessagePort(port)
    return { u: u, port: port }
end function

' Attend la réponse (20 s au plus). code 0 = pas de réponse.
function attendre(r as Object, lancee as Boolean) as Object
    if not lancee then return { code: 0, corps: "" }
    msg = wait(20000, r.port)
    if type(msg) = "roUrlEvent" then return { code: msg.GetResponseCode(), corps: msg.GetString() }
    r.u.AsyncCancel()
    return { code: 0, corps: "" }
end function

function lireJson(texte as String) as Dynamic
    if texte = invalid or Len(texte) = 0 then return invalid
    return ParseJson(texte)
end function


' ---------- Connexion de la TV : elle affiche un code, on le tape dans AMÉUX Flux ----------

' Demande en cours gardée en mémoire : l'économiseur peut se fermer et se rouvrir avec le même code.
function demandeGardee() as Dynamic
    reg = memoire()
    if not reg.Exists("demande") then return invalid
    d = ParseJson(reg.Read("demande"))
    if d = invalid or d.code = invalid or d.secret = invalid or d.expire = invalid then return invalid
    maintenant = CreateObject("roDateTime").AsSeconds()
    if d.expire - maintenant < 60 then return invalid
    return d
end function

function demande() as Object
    d = demandeGardee()
    if d <> invalid then return { ok: true, code: d.code }
    r = nouvelleRequete(FLUX_URL() + "/api/affichage/demande")
    r.u.AddHeader("Content-Type", "application/json")
    rep = attendre(r, r.u.AsyncPostFromString("{}"))
    data = lireJson(rep.corps)
    print "[ameux] demande de code : "; rep.code
    if rep.code <> 200 or data = invalid or data.code = invalid or data.secret = invalid then return { ok: false, code: rep.code }
    expire = CreateObject("roDateTime")
    expire.FromISO8601String(data.expireLe)
    reg = memoire()
    reg.Write("demande", FormatJson({ code: data.code, secret: data.secret, expire: expire.AsSeconds() }))
    reg.Flush()
    return { ok: true, code: data.code }
end function

function etatDemande() as Object
    d = demandeGardee()
    if d = invalid then return { ok: true, expire: true }
    r = nouvelleRequete(FLUX_URL() + "/api/affichage/demande/etat")
    r.u.AddHeader("Content-Type", "application/json")
    rep = attendre(r, r.u.AsyncPostFromString(FormatJson({ secret: d.secret })))
    data = lireJson(rep.corps)
    if rep.code <> 200 or data = invalid then return { ok: false }
    if data.jeton <> invalid
        garderJeton(data.jeton)
        print "[ameux] TV connectée"
        return { ok: true, jumele: true }
    end if
    if data.etat = "expire"
        reg = memoire()
        reg.Delete("demande")
        reg.Flush()
        return { ok: true, expire: true }
    end if
    return { ok: true }
end function

function liste() as Object
    jeton = lireJeton()
    if jeton = "" then return { ok: false, nonJumele: true }
    r = nouvelleRequete(FLUX_URL() + "/api/roku")
    r.u.AddHeader("Authorization", "Bearer " + jeton)
    rep = attendre(r, r.u.AsyncGetToString())
    print "[ameux] réponse d'AMÉUX Flux : "; rep.code
    if rep.code = 401
        oublierJeton()   ' écran déconnecté dans Flux : il faudra le reconnecter
        return { ok: false, nonJumele: true }
    end if
    data = lireJson(rep.corps)
    if rep.code = 200 and data <> invalid then return { ok: true, liste: data }
    return { ok: false, code: rep.code }
end function

' Police Satoshi (Fontshare) copiée dans la mémoire temporaire de la TV, pour l'heure et les bandeaux.
function police(adresse as String) as Object
    fichier = "tmp:/satoshi-noir.ttf"
    if CreateObject("roFileSystem").Exists(fichier) then return { ok: true, fichier: fichier }
    r = nouvelleRequete(adresse)
    rep = attendre(r, r.u.AsyncGetToFile(fichier))
    if rep.code = 200 then return { ok: true, fichier: fichier }
    return { ok: false }
end function

' ---------- Copies locales (cachefs:) : l'écran continue de tourner pendant une coupure d'Internet ----------

function DOSSIER_CACHE() as String
    return "cachefs:/ameux"
end function

function empreinte(texte as String) as String
    octets = CreateObject("roByteArray")
    octets.FromAsciiString(texte)
    md5 = CreateObject("roEVPDigest")
    md5.Setup("md5")
    return md5.Process(octets)
end function

' requete = { images: [{ cle, url }], garder: [chemins], etat: texte } → { ok, fichiers: { cle: chemin } }
' Télécharge les images pas encore copiées, garde la liste (etat.json), efface les copies qui ne servent plus.
function garderImages(requete as Dynamic) as Object
    if requete = invalid then return { ok: false }
    fs = CreateObject("roFileSystem")
    if not fs.Exists(DOSSIER_CACHE()) then fs.CreateDirectory(DOSSIER_CACHE())
    fichiers = {}
    utiles = {}
    for each chemin in requete.garder
        utiles[chemin] = true
    end for
    for each image in requete.images
        if image.url <> invalid and image.url <> ""
            chemin = DOSSIER_CACHE() + "/" + empreinte(image.url) + ".img"
            if not fs.Exists(chemin)
                r = nouvelleRequete(image.url)
                rep = attendre(r, r.u.AsyncGetToFile(chemin + ".part"))
                if rep.code = 200 then fs.Rename(chemin + ".part", chemin) else fs.Delete(chemin + ".part")
            end if
            if fs.Exists(chemin)
                fichiers[image.cle] = chemin
                utiles[chemin] = true
            end if
        end if
    end for
    if requete.etat <> invalid then WriteAsciiFile(DOSSIER_CACHE() + "/etat.json", requete.etat)
    for each nom in fs.GetDirectoryListing(DOSSIER_CACHE())
        chemin = DOSSIER_CACHE() + "/" + nom
        if nom <> "etat.json" and utiles[chemin] = invalid then fs.Delete(chemin)
    end for
    return { ok: true, fichiers: fichiers }
end function

' Dernière liste gardée (après un redémarrage sans Internet).
function lireEtat() as Object
    chemin = DOSSIER_CACHE() + "/etat.json"
    if not CreateObject("roFileSystem").Exists(chemin) then return { ok: false }
    etat = ParseJson(ReadAsciiFile(chemin))
    if etat = invalid then return { ok: false }
    return { ok: true, etat: etat }
end function
