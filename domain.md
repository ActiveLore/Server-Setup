# New domain for VPS

DNS: add an `A` and/or `AAAA` record pointing to the VPS IP.

Folder:

```bash
sudo mkdir -p /var/www/website
```

```sudo nano /etc/apache2/sites-available/website.conf```

Paste:

```apache
<VirtualHost *:80>
    ServerName website.com
    ServerAlias www.website.com
    DocumentRoot /var/www/html/website

    <Directory /var/www/html/website>
        Options -Indexes +FollowSymLinks
        AllowOverride All
        Require all granted
    </Directory>

    ErrorLog ${APACHE_LOG_DIR}/newsite-error.log
    CustomLog ${APACHE_LOG_DIR}/newsite-access.log combined
</VirtualHost>
```

Enable it and get a certificate:

```bash
sudo a2ensite website
sudo apache2ctl configtest && sudo systemctl reload apache2
sudo certbot --apache -d example.com -d www.example.com
```

Finally, ```sudo chown -R <username>:www-data /var/www/subdomain```
