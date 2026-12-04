# Adding subdomains

Add a DNS record

- Type `A`, name `subdomain`, value: your VPS's IPv4 address
- Add an `AAAA` record too if you serve over IPv6. If there's an old or wildcard `AAAA` pointing elsewhere, certificate validation can fail.

Create a folder and put the files in it:

```bash
sudo mkdir -p /var/www/subdomain
```
Create file:

```sudo nano /etc/apache2/sites-available/subdomain.conf```

Add the virtual host in `/etc/apache2/sites-available/subdomain.conf`:

```apache
<VirtualHost *:80>
    ServerName subdomain.website.com
    DocumentRoot /var/www/subdomain

    <Directory /var/www/subdomain>
        Options -Indexes +FollowSymLinks
        AllowOverride None
        Require all granted
    </Directory>

    ErrorLog ${APACHE_LOG_DIR}/subdomain-error.log
    CustomLog ${APACHE_LOG_DIR}/subdomain-access.log combined
</VirtualHost>
```

Then enable it:

```bash
sudo a2ensite subdomain
sudo apache2ctl configtest
sudo systemctl reload apache2
```

Add HTTPS once the DNS record resolves check with `dig +short subdomain.website.com`

```bash
sudo certbot --apache -d subdomain.website.com
```

Finally, change owner to upload files:

```sudo chown -R <username>:www-data /var/www/subdomain```
