{
  flake.modules.nixos.naitoh =
    {
      lib,
      config,
      pkgs,
      ...
    }:
    let
      inherit (config.me) domain services;

      proxyAuthServices = lib.filterAttrs (_: service: service.proxyAuthSecret != null) services;

      authEnv = name: "AUTH_${lib.toUpper (lib.replaceStrings [ "-" ] [ "_" ] name)}";

      errorPages = {
        "403" = {
          codes = "403";
          title = "Access denied";
          message = "You don't have permission to access this resource.";
          action = "Back to homepage";
          href = "https://${domain}";
        };

        "404" = {
          codes = "404";
          title = "Not found";
          message = "The requested page or service does not exist.";
          action = "Back to homepage";
          href = "https://${domain}";
        };

        "413" = {
          codes = "413";
          title = "Request too large";
          message = "The request exceeds the server's allowed size.";
          action = "Back to homepage";
          href = "https://${domain}";
        };

        "50x" = {
          codes = "500 502 503 504";
          title = "Temporarily unavailable";
          message = "The service may be restarting or experiencing an issue.";
          action = "Retry";
          href = "";
        };
      };

      errorRoot = pkgs.linkFarm "error-pages" (
        lib.mapAttrsToList (name: page: {
          name = "${name}.html";
          path = pkgs.writeText "${name}.html" (
            lib.replaceStrings
              [ "@code@" "@title@" "@message@" "@action@" "@href@" ]
              [ name page.title page.message page.action page.href ]
              (builtins.readFile ./error.html)
          );
        }) errorPages
      );

      errorConfig = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: page: ''
          handle_errors ${page.codes} {
            root * ${errorRoot}
            rewrite * /${name}.html
            header Cache-Control "no-store"
            file_server
          }
        '') errorPages
      );

      mkHost = extraConfig: {
        useACMEHost = domain;
        extraConfig = ''
          import errors
          ${extraConfig}
        '';
      };

      mkSubDomain =
        name:
        {
          port,
          root,
          path,
          sso,
          proxyAuthSecret,
          extraConfig,
          proxyExtraConfig,
          ...
        }:
        mkHost ''
          route {
            ${lib.optionalString (path != "") ''
              @root {
                path /
                query ""
              }
              redir @root /${path} 302
            ''}

            ${lib.optionalString sso "import sso"}

            ${extraConfig}

            ${
              if root != null then
                ''
                  root * ${root}
                  file_server
                ''
              else
                ''
                  reverse_proxy 127.0.0.1:${toString port} {
                    ${lib.optionalString (proxyAuthSecret != null) ''
                      header_up Authorization "Basic {env.${authEnv name}}"
                    ''}
                    ${proxyExtraConfig}
                  }
                ''
            }
          }
        '';

      generatedHtml =
        let
          visible = lib.filterAttrs (_: service: service.visible) services;
          links = lib.concatStringsSep "\n" (
            lib.mapAttrsToList (name: service: ''<li><a href="${service.url}">${name}</a></li>'') visible
          );
        in
        # html
        ''
          <!DOCTYPE html>
          <html>
            <head>
              <meta charset="utf-8">
              <title>~/homelab</title>
              <style type="text/css">
              ${builtins.readFile ./style.css}
              </style>
              <link rel="icon" href="./img/tux.png">
            </head>
            <body>
              <h1>~/homelab</h1>

              <div class="marquee-wrap"><span>bonjour &nbsp;&nbsp;&nbsp;&nbsp;·&nbsp;&nbsp;&nbsp;&nbsp; c'est la liste des services en gros &nbsp;&nbsp;&nbsp;&nbsp;·&nbsp;&nbsp;&nbsp;&nbsp; il faut cliquer sur les liens &nbsp;&nbsp;&nbsp;&nbsp;·&nbsp;&nbsp;&nbsp;&nbsp; c'est long là &nbsp;&nbsp;&nbsp;&nbsp;·&nbsp;&nbsp;&nbsp;&nbsp; (salut) </span></div>

              <hr>

              <ul id="services">
                ${links}
              </ul>

              <hr>

              <div class="badge-banner">
                <img src="./img/gnu-linux.gif">
                <img src="./img/neovim.gif">
                <img src="./img/nixos.png">
                <img src="./img/jellyfin.gif">
                <img src="./img/bitwarden.gif">
                <img src="./img/grapheneos.gif">
                <img src="./img/steam.gif">
                <img src="./img/gaywebring.gif">
                <img src="./img/vocaloid.gif">
                <img src="./img/stop.gif">
              </div>
            </body>
          </html>
        '';

      homepage = pkgs.linkFarm "homelab" [
        {
          name = "index.html";
          path = pkgs.writeText "index.html" generatedHtml;
        }
        {
          name = "img";
          path = ./img;
        }
      ];
    in
    {
      assertions = lib.mapAttrsToList (name: service: {
        assertion = service.sso && service.port != null && service.root == null;
        message = "${name}: proxyAuthSecret requires a proxied service with SSO";
      }) proxyAuthServices;

      services.caddy = {
        enable = true;
        openFirewall = true;

        environmentFile = config.sops.templates."caddy.env".path;

        globalConfig = ''
          auto_https disable_certs
          admin unix//run/caddy/admin.sock
          persist_config off
        '';

        extraConfig = ''
          (errors) {
            ${errorConfig}
          }

          (sso) {
            route {
              error /oauth2/auth 404

              reverse_proxy /oauth2/* 127.0.0.1:4180 {
                header_up X-Real-IP {remote_host}
                header_up X-Forwarded-Uri {uri}
                header_up X-Auth-Request-Redirect {uri}
              }

              request_header -X-Auth-Request-Preferred-Username

              forward_auth 127.0.0.1:4180 {
                uri /oauth2/auth
                header_up X-Real-IP {remote_host}
                copy_headers X-Auth-Request-Preferred-Username

                @unauthenticated status 401
                handle_response @unauthenticated {
                  reverse_proxy 127.0.0.1:4180 {
                    method GET
                    rewrite /oauth2/start?
                    header_up X-Real-IP {remote_host}
                    header_up X-Forwarded-Uri {http.request.orig_uri}
                    header_up X-Auth-Request-Redirect {http.request.orig_uri}
                  }
                }

                @denied status 403
                handle_response @denied {
                  error 403
                }

                @failed status 5xx
                handle_response @failed {
                  error 502
                }
              }
            }
          }

          http://${domain}, http://*.${domain} {
            redir https://{host}{uri} 308
          }

          http:// {
            abort
          }

          https:// {
            abort
          }
        '';

        virtualHosts = {
          "${domain}" = mkHost ''
            root * ${homepage}
            file_server
          '';

          "*.${domain}" = mkHost ''
            error 404
          '';

          "router.${domain}" = mkHost ''
            reverse_proxy http://${config.me.networkIps.gateway} {
              header_up Host ${config.me.networkIps.gateway}
            }
          '';
        }
        // lib.mapAttrs' (
          name: service: lib.nameValuePair "${service.subdomain}.${domain}" (mkSubDomain name service)
        ) services;
      };

      systemd.services.caddy.serviceConfig = {
        RuntimeDirectory = "caddy";
        RuntimeDirectoryMode = "0700";
      };

      me.hostSecrets = {
        cloudflare_dns_token = { };
      }
      // lib.mapAttrs' (_: service: lib.nameValuePair service.proxyAuthSecret { }) proxyAuthServices;

      sops.templates = {
        "cloudflare.env".content = ''
          CLOUDFLARE_DNS_API_TOKEN=${config.sops.placeholder.cloudflare_dns_token}
        '';

        "caddy.env" = {
          restartUnits = [ "caddy.service" ];

          content = lib.concatStringsSep "\n" (
            lib.mapAttrsToList (name: service: ''
              ${authEnv name}=${config.sops.placeholder.${service.proxyAuthSecret}}
            '') proxyAuthServices
          );
        };
      };

      persist.directories = [
        "/var/lib/acme"
        {
          directory = "/var/lib/caddy";
          inherit (config.services.caddy) user group;
          mode = "0700";
        }
      ];

      security.acme = {
        acceptTerms = true;
        defaults.email = "acme.ranked@0xaa.me";

        certs."${domain}" = {
          extraDomainNames = [ "*.${domain}" ];
          dnsProvider = "cloudflare";
          environmentFile = config.sops.templates."cloudflare.env".path;
          webroot = null;
        };
      };
    };
}
