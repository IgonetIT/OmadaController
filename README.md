# Omada Tools - Ubuntu Server 24.04 / 26.04 LTS (amd64)

Installer e updater per TP-Link Omada Software Controller su Ubuntu Server.

## Contenuto

- `install-omada.sh`: installazione iniziale di Omada, dipendenze e comando `omada-update`.
- `omada-update`: aggiorna dipendenze e controller all'ultima versione disponibile.

## Requisiti

- Ubuntu Server 24.04 LTS o 26.04 LTS, architettura amd64.
- CPU esposta alla VM con AVX (su Proxmox usare tipo CPU `host`).
- Connessione Internet HTTPS in uscita.
- Snapshot/backup Proxmox prima della prima installazione.
- Non eseguire l'installer sopra un controller già operativo: usare `omada-update`.

## Installazione con un solo comando da GitHub

Repository pubblico: `IgonetIT/OmadaController`.

```bash
curl -fsSL https://raw.githubusercontent.com/IgonetIT/OmadaController/main/install-omada.sh | sudo bash -s -- https://raw.githubusercontent.com/IgonetIT/OmadaController/main
```

Il secondo URL (argomento dopo `--`) permette all'installer di scaricare `omada-update` dallo stesso repository; può essere omesso perché è già il valore predefinito.

In alternativa, per rivedere lo script prima di eseguirlo come root:

```bash
curl -fsSL https://raw.githubusercontent.com/IgonetIT/OmadaController/main/install-omada.sh -o install-omada.sh
curl -fsSL https://raw.githubusercontent.com/IgonetIT/OmadaController/main/omada-update -o omada-update
less install-omada.sh
chmod 750 install-omada.sh omada-update
sudo ./install-omada.sh
```

> Nota di sicurezza: eseguire come root uno script scaricato da Internet è rischioso. Usare un repository fidato e verificare il contenuto, soprattutto dopo modifiche.

## Installazione locale

Estrarre `install-omada.sh` e `omada-update` nella stessa cartella:

```bash
chmod 750 install-omada.sh omada-update
sudo ./install-omada.sh
```

## Cosa fa l'installer

1. Verifica Ubuntu 24.04/26.04 LTS, architettura amd64 e supporto AVX.
2. Installa `openjdk-21-jre-headless`, `jsvc`, `curl`, `gnupg`, `python3` e gli strumenti MongoDB.
3. Configura il repository MongoDB 8.0:
   - Ubuntu 24.04: suite `jammy` (come indicato da TP-Link).
   - Ubuntu 26.04: suite `noble` (MongoDB 8.0 non pubblica pacchetti server per `resolute` e Omada 6.4 supporta al massimo MongoDB 8.x).
4. Scarica dalla pagina ufficiale TP-Link il pacchetto `.deb` Linux x64 più recente.
5. Verifica dominio HTTPS, dimensione, nome pacchetto (`omadac`), architettura (`amd64` o `all`) e corrispondenza della versione.
6. Installa Omada e copia `omada-update` in `/usr/local/sbin/omada-update`.

## Aggiornamento

```bash
# Controllo soltanto: non installa nulla e non scarica il .deb
sudo omada-update --check

# Aggiorna dipendenze e controller, con conferma
sudo omada-update

# Aggiorna senza conferma (non consigliato in produzione)
sudo omada-update --yes
```

Quando è disponibile un aggiornamento, `omada-update` crea prima il backup, poi rifà `apt-get update` e reinstalla/aggiorna OpenJDK 21, JSVC, MongoDB 8.0 e i tool MongoDB, quindi scarica e installa l'ultimo controller disponibile.

## Backup e log

- Prima dell'aggiornamento vengono fermati Omada e MongoDB.
- Viene creato un archivio dei percorsi presenti:
  - `/opt/tplink/EAPController/data`
  - `/opt/tplink/EAPController/properties`
  - `/var/lib/mongodb`
- I backup sono in `/var/backups/omada`; vengono conservati gli ultimi 7.
- Log: `/var/log/omada-update.log`.
- Il backup automatico è una copia di emergenza: non sostituisce il backup dalla GUI Omada né uno snapshot/backup VM Proxmox verificato.

## Note operative

- **Ubuntu 26.04**: TP-Link non elenca ancora ufficialmente 26.04 tra i sistemi supportati per Omada 6.4 (la pagina riporta Ubuntu 20.04/22.04/24.04 e Debian 11/12). Gli script la gestiscono usando MongoDB 8.0 della suite `noble` (24.04), che è la build 8.0 più vicina disponibile. Provare prima in una VM/snapshot.
- **Upgrade a 6.4**: TP-Link richiede almeno la 6.3.0 come versione di partenza. Se si arriva da una versione precedente, aggiornare prima a 6.3.x.
- **MongoDB**: Omada 6.4 richiede MongoDB 4.4-8.x; MongoDB 9.x non è supportato. Lo script installa la serie 8.0.
- **Java**: Omada 6.4+ richiede OpenJDK 21 o successivo. Se sul sistema è selezionato un Java più vecchio, scegliere OpenJDK 21 con `sudo update-alternatives --config java`.
- **Parser pagina TP-Link**: se TP-Link cambia il markup della pagina download, lo script termina senza installare nulla. Aggiornare il parser dopo aver verificato la nuova pagina.
- **Firma pacchetto**: TP-Link non espone sempre un checksum/firma verificabile del `.deb`. Lo script si affida a HTTPS/TLS e ai controlli su formato, metadati e versione.
- Non vengono aperte porte firewall e la console non viene esposta su Internet.

## Repository GitHub

Repository pubblico: <https://github.com/IgonetIT/OmadaController>
