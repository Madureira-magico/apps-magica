#!/bin/bash
# Monta todos os apps da pasta apps/ e prepara a página de instalação em site/
set -euo pipefail
RAIZ="$(pwd)"
DONO="$(echo "${GITHUB_REPOSITORY_OWNER:-madureira-magico}" | tr "[:upper:]" "[:lower:]")"
REPO="${GITHUB_REPOSITORY#*/}"
PAGINA="https://$DONO.github.io/$REPO"
NUM="$((100 + ${GITHUB_RUN_NUMBER:-1}))"   # sempre maior que as montagens antigas (bola-app)
mkdir -p site
LINKS=""
# nome de um perfil da Apple instalado (para saber se o perfil próprio de um app já chegou)
perfil_instalado(){
  for f in "$HOME/Library/MobileDevice/Provisioning Profiles"/*.mobileprovision; do
    [ -f "$f" ] || continue
    [ "$(security cms -D -i "$f" 2>/dev/null | plutil -extract Name raw - 2>/dev/null)" = "$1" ] && return 0
  done
  return 1
}

for conf in apps/*/app.conf; do
  ID="$(basename "$(dirname "$conf")")"
  NOME=""; BUNDLE=""; VERSAO="1.0"; ESCONDER_INDICADOR=0; MANTER_ACESA=0; SEGUNDO_PLANO=0; DEITAR=0; ADIAR_BAIXO=0; REDE_LOCAL=0; PERFIL=""; HOTSPOT=0; RELOGIO=0
  source "$conf"
  echo "::group::Montando $NOME ($BUNDLE)"
  T="$RAIZ/build/$ID"; rm -rf "$T"; mkdir -p "$T/App/Assets.xcassets/AppIcon.appiconset"
  cp comum/*.swift comum/*.js "$T/App/"
  [ -d "apps/$ID/extras" ] && cp -R "apps/$ID/extras/." "$T/App/" || true
  cp -R "apps/$ID/www" "$T/www"
  rm -f "$T/www/sw.js"
  cp "apps/$ID/icone.png" "$T/App/Assets.xcassets/AppIcon.appiconset/icone.png"
  cat > "$T/App/Assets.xcassets/Contents.json" <<J
{"info":{"author":"xcode","version":1}}
J
  cat > "$T/App/Assets.xcassets/AppIcon.appiconset/Contents.json" <<J
{"images":[{"filename":"icone.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
J
  # app de Apple Watch embutido (quando o app tem a pasta relogio/ e RELOGIO=1)
  if [ "$RELOGIO" = "1" ]; then
    mkdir -p "$T/Relogio/Assets.xcassets/AppIcon.appiconset"
    cp apps/"$ID"/relogio/*.swift "$T/Relogio/"
    cp apps/"$ID"/relogio/*.png "$T/Relogio/" 2>/dev/null || true
    cp "apps/$ID/icone.png" "$T/Relogio/Assets.xcassets/AppIcon.appiconset/icone.png"
    cat > "$T/Relogio/Assets.xcassets/Contents.json" <<J
{"info":{"author":"xcode","version":1}}
J
    cat > "$T/Relogio/Assets.xcassets/AppIcon.appiconset/Contents.json" <<J
{"images":[{"filename":"icone.png","idiom":"universal","platform":"watchos","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
J
  fi
  if [ "$ESCONDER_INDICADOR" = "1" ]; then IND=true; else IND=false; fi
  if [ "$MANTER_ACESA" = "1" ]; then ACESA=true; else ACESA=false; fi
  if [ "$ADIAR_BAIXO" = "1" ]; then ADIAR=true; else ADIAR=false; fi
  if [ "$DEITAR" = "1" ]; then GIRO="[UIInterfaceOrientationPortrait, UIInterfaceOrientationLandscapeLeft, UIInterfaceOrientationLandscapeRight]"; DEITA=true; else GIRO="[UIInterfaceOrientationPortrait]"; DEITA=false; fi
  if [ "$REDE_LOCAL" = "1" ]; then REDE="        NSLocalNetworkUsageDescription: \"Para conversar com o aparelho de mágica pelo Wi-Fi.\"
        NSAppTransportSecurity:
          NSAllowsArbitraryLoads: true
          NSAllowsLocalNetworking: true"; else REDE=""; fi
  # perfil próprio do app (com capacidades extras, ex.: Hotspot); sem ele usa o perfil de todos e fica sem a capacidade
  USAR_PERFIL="Apps Magica AdHoc"; ENTS=""
  if [ -n "$PERFIL" ] && perfil_instalado "$PERFIL"; then
    USAR_PERFIL="$PERFIL"
    if [ "$HOTSPOT" = "1" ]; then ENTS="    entitlements:
      path: App/App.entitlements
      properties:
        com.apple.developer.networking.HotspotConfiguration: true"; fi
  elif [ -n "$PERFIL" ]; then
    echo "::warning::$NOME: perfil \"$PERFIL\" ainda não está em perfis/ — montando com o perfil de todos (sem Hotspot)"
  fi
  if [ "$SEGUNDO_PLANO" = "1" ]; then FUNDO="        UIBackgroundModes: [audio, bluetooth-central]"; else FUNDO=""; fi
  # app de Apple Watch embutido: dependência no app de iPhone + alvo watchOS + entrada no ExportOptions
  DEP=""; WATCH=""; EXPORT_WATCH=""
  if [ "$RELOGIO" = "1" ]; then
    DEP="    dependencies:
      - target: Relogio
        embed: true"
    WATCH="  Relogio:
    type: application
    platform: watchOS
    sources:
      - path: Relogio
    info:
      path: Relogio/Info.plist
      properties:
        CFBundleDisplayName: \"Relógio\"
        CFBundleShortVersionString: \"$VERSAO\"
        CFBundleVersion: \"$NUM\"
        WKApplication: true
        WKCompanionAppBundleIdentifier: \"$BUNDLE\"
        UILaunchScreen: {}
        ITSAppUsesNonExemptEncryption: false
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: \"$BUNDLE.watchkitapp\"
        PRODUCT_NAME: Relogio
        TARGETED_DEVICE_FAMILY: \"4\"
        WATCHOS_DEPLOYMENT_TARGET: \"10.0\"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        SWIFT_VERSION: \"5.0\"
        CURRENT_PROJECT_VERSION: \"$NUM\"
        MARKETING_VERSION: \"$VERSAO\"
        GENERATE_INFOPLIST_FILE: NO
        CODE_SIGN_STYLE: Manual
        DEVELOPMENT_TEAM: 5S5LGDW32A
        CODE_SIGN_IDENTITY: \"Apple Distribution\"
        PROVISIONING_PROFILE_SPECIFIER: \"Apps Magica AdHoc\""
    EXPORT_WATCH="<key>$BUNDLE.watchkitapp</key><string>Apps Magica AdHoc</string>"
  fi
  cat > "$T/project.yml" <<Y
name: App
options:
  deploymentTarget:
    iOS: "15.0"
targets:
  App:
    type: application
    platform: iOS
    scheme: {}
$DEP
    sources:
      - path: App
      - path: www
        type: folder
        buildPhase: resources
    info:
      path: App/Info.plist
      properties:
        CFBundleDisplayName: "$NOME"
        CFBundleShortVersionString: "$VERSAO"
        CFBundleVersion: "\$(CURRENT_PROJECT_VERSION)"
        UILaunchScreen: {}
        UIRequiresFullScreen: true
        UIStatusBarHidden: true
        UIViewControllerBasedStatusBarAppearance: true
        UISupportedInterfaceOrientations: $GIRO
        NSCameraUsageDescription: "Para escolher imagens."
        NSPhotoLibraryUsageDescription: "Para escolher imagens."
        NSMicrophoneUsageDescription: "Para ouvir comandos de voz."
        NSSpeechRecognitionUsageDescription: "Para entender comandos de voz."
        ITSAppUsesNonExemptEncryption: false
        EsconderIndicador: $IND
        ManterTelaAcesa: $ACESA
        AdiarGestoBaixo: $ADIAR
        PermiteDeitar: $DEITA
$FUNDO
$REDE
        NSBluetoothAlwaysUsageDescription: "Para conversar com os aparelhos de mágica (relógio, Post-It)."
$ENTS
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: "$BUNDLE"
        PRODUCT_NAME: App
        TARGETED_DEVICE_FAMILY: "1"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        SWIFT_VERSION: "5.0"
        CURRENT_PROJECT_VERSION: "$NUM"
        MARKETING_VERSION: "$VERSAO"
        CODE_SIGN_STYLE: Manual
        DEVELOPMENT_TEAM: 5S5LGDW32A
        CODE_SIGN_IDENTITY: "Apple Distribution"
        PROVISIONING_PROFILE_SPECIFIER: "$USAR_PERFIL"
$WATCH
Y
  cat > "$T/ExportOptions.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>ad-hoc</string>
  <key>teamID</key><string>5S5LGDW32A</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key><dict><key>$BUNDLE</key><string>$USAR_PERFIL</string>$EXPORT_WATCH</dict>
  <key>compileBitcode</key><false/>
  <key>stripSwiftSymbols</key><true/>
</dict></plist>
P
  # apps com relógio embutido NÃO passam -sdk iphoneos (senão o alvo watchOS seria compilado como iPhone);
  # o -destination já basta e cada alvo compila para a sua plataforma
  if [ "$RELOGIO" = "1" ]; then SDKARG=""; else SDKARG="-sdk iphoneos"; fi
  ( cd "$T" && xcodegen generate \
    && xcodebuild -project App.xcodeproj -scheme App -configuration Release $SDKARG \
         -destination 'generic/platform=iOS' -archivePath "$T/App.xcarchive" archive \
    && xcodebuild -exportArchive -archivePath "$T/App.xcarchive" \
         -exportOptionsPlist "$T/ExportOptions.plist" -exportPath "$T/saida" )
  mkdir -p "site/$ID"
  cp "$T/saida/App.ipa" "site/$ID/$ID.ipa"
  cp "apps/$ID/icone.png" "site/$ID/icone.png"
  cat > "site/$ID/manifest.plist" <<M
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>items</key><array><dict>
  <key>assets</key><array>
    <dict><key>kind</key><string>software-package</string><key>url</key><string>$PAGINA/$ID/$ID.ipa</string></dict>
    <dict><key>kind</key><string>display-image</string><key>url</key><string>$PAGINA/$ID/icone.png</string></dict>
    <dict><key>kind</key><string>full-size-image</string><key>url</key><string>$PAGINA/$ID/icone.png</string></dict>
  </array>
  <key>metadata</key><dict>
    <key>bundle-identifier</key><string>$BUNDLE</string>
    <key>bundle-version</key><string>$VERSAO</string>
    <key>kind</key><string>software</string>
    <key>title</key><string>$NOME</string>
  </dict>
</dict></array></dict></plist>
M
  [ -d "apps/$ID/web" ] && cp -R "apps/$ID/web/." "site/$ID/" || true
  LINKS="$LINKS<a class=\"app\" href=\"itms-services://?action=download-manifest&amp;url=$PAGINA/$ID/manifest.plist\"><img src=\"$ID/icone.png\" alt=\"\"><span><b>$NOME</b><small>Toque para instalar ou atualizar</small></span></a>"
  echo "::endgroup::"
done

# ===== App nativo "Hermes" (HermesEnabler) — fora do esquema das cascas web =====
# É um app nativo de verdade (iPhone + relógio + núcleo em C), por isso usa o
# próprio projeto Xcode (hermes-src/), e não o xcodegen das cascas.
if [ -d hermes-src ]; then
  echo "::group::Montando Hermes (HermesEnabler)"
  HBUNDLE="br.com.ricardomadureira.hermes"
  HT="$RAIZ/build/hermes"; rm -rf "$HT"; cp -R hermes-src "$HT"
  cat > "$HT/ExportOptions.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>ad-hoc</string>
  <key>teamID</key><string>5S5LGDW32A</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key><dict>
    <key>$HBUNDLE</key><string>Apps Magica AdHoc</string>
    <key>$HBUNDLE.watchkitapp</key><string>Hermes Watch AdHoc</string>
  </dict>
  <key>compileBitcode</key><false/>
  <key>stripSwiftSymbols</key><true/>
</dict></plist>
P
  # o projeto Xcode original é de um Xcode mais novo (formato 110); recriamos
  # com xcodegen (que o servidor já tem), igual às cascas. App group fora.
  cat > "$HT/project.yml" <<Y
name: Hermes
options:
  deploymentTarget:
    iOS: "17.0"
    watchOS: "26.0"
targets:
  HermesCompanion:
    type: application
    platform: iOS
    dependencies:
      - target: HermesEnabler2
        embed: true
    sources:
      - path: HermesCompanion
    info:
      path: HermesCompanion/Info.plist
      properties:
        CFBundleDisplayName: "Hermes"
        CFBundleShortVersionString: "1.0"
        CFBundleVersion: "$NUM"
        UILaunchScreen: {}
        ITSAppUsesNonExemptEncryption: false
        UISupportedInterfaceOrientations: [UIInterfaceOrientationPortrait]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: "$HBUNDLE"
        PRODUCT_NAME: HermesCompanion
        TARGETED_DEVICE_FAMILY: "1,2"
        SWIFT_VERSION: "5.0"
        MARKETING_VERSION: "1.0"
        CURRENT_PROJECT_VERSION: "$NUM"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        CODE_SIGN_STYLE: Manual
        DEVELOPMENT_TEAM: 5S5LGDW32A
        CODE_SIGN_IDENTITY: "Apple Distribution"
        PROVISIONING_PROFILE_SPECIFIER: "Apps Magica AdHoc"
  HermesEnabler2:
    type: application
    platform: watchOS
    sources:
      - path: HermesEnabler2
        excludes:
          - "HermesEnabler2.entitlements"
          - "Gester-LICENSE.txt"
    info:
      path: HermesEnabler2/Info.plist
      properties:
        CFBundleDisplayName: "Hermes"
        CFBundleShortVersionString: "1.0"
        CFBundleVersion: "$NUM"
        WKApplication: true
        WKCompanionAppBundleIdentifier: "$HBUNDLE"
        UILaunchScreen: {}
        ITSAppUsesNonExemptEncryption: false
    entitlements:
      path: HermesEnabler2/HermesEnabler2.entitlements
      properties:
        com.apple.security.application-groups:
          - group.br.com.ricardomadureira.hermes
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: "$HBUNDLE.watchkitapp"
        PRODUCT_NAME: HermesEnabler2
        TARGETED_DEVICE_FAMILY: "4"
        WATCHOS_DEPLOYMENT_TARGET: "26.0"
        SWIFT_VERSION: "5.0"
        SWIFT_OBJC_BRIDGING_HEADER: "HermesEnabler2/Bridging-Header.h"
        MARKETING_VERSION: "1.0"
        CURRENT_PROJECT_VERSION: "$NUM"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        CODE_SIGN_STYLE: Manual
        DEVELOPMENT_TEAM: 5S5LGDW32A
        CODE_SIGN_IDENTITY: "Apple Distribution"
        PROVISIONING_PROFILE_SPECIFIER: "Hermes Watch AdHoc"
Y
  rm -rf "$HT/HermesEnabler2.xcodeproj"
  if ( cd "$HT" && xcodegen generate \
    && xcodebuild -project Hermes.xcodeproj -scheme HermesCompanion -configuration Release \
         -destination 'generic/platform=iOS' -archivePath "$HT/Hermes.xcarchive" archive \
    && xcodebuild -exportArchive -archivePath "$HT/Hermes.xcarchive" \
         -exportOptionsPlist "$HT/ExportOptions.plist" -exportPath "$HT/saida" ) \
     && ls "$HT"/saida/*.ipa >/dev/null 2>&1; then
  mkdir -p site/hermes
  cp "$HT"/saida/*.ipa "site/hermes/hermes.ipa"
  cp hermes-src/icone.png "site/hermes/icone.png"
  cat > "site/hermes/manifest.plist" <<M
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>items</key><array><dict>
  <key>assets</key><array>
    <dict><key>kind</key><string>software-package</string><key>url</key><string>$PAGINA/hermes/hermes.ipa</string></dict>
    <dict><key>kind</key><string>display-image</string><key>url</key><string>$PAGINA/hermes/icone.png</string></dict>
    <dict><key>kind</key><string>full-size-image</string><key>url</key><string>$PAGINA/hermes/icone.png</string></dict>
  </array>
  <key>metadata</key><dict>
    <key>bundle-identifier</key><string>$HBUNDLE</string>
    <key>bundle-version</key><string>1.0</string>
    <key>kind</key><string>software</string>
    <key>title</key><string>Hermes</string>
  </dict>
</dict></array></dict></plist>
M
  LINKS="$LINKS<a class=\"app\" href=\"itms-services://?action=download-manifest&amp;url=$PAGINA/hermes/manifest.plist\"><img src=\"hermes/icone.png\" alt=\"\"><span><b>Hermes</b><small>Toque para instalar ou atualizar</small></span></a>"
  else
    echo "::warning::Hermes nao compilou nesta montagem; os outros apps seguem normais"
  fi
  echo "::endgroup::"
fi

# ===== App nativo "Clocky" (mostra faces dentro de um app; nao mexe no sistema) =====
if [ -d clocky-src ]; then
  echo "::group::Montando Clocky"
  CBUNDLE="br.com.ricardomadureira.clocky"
  CT="$RAIZ/build/clocky"; rm -rf "$CT"; cp -R clocky-src "$CT"
  cat > "$CT/ExportOptions.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>ad-hoc</string>
  <key>teamID</key><string>5S5LGDW32A</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>Apple Distribution</string>
  <key>provisioningProfiles</key><dict>
    <key>$CBUNDLE</key><string>Apps Magica AdHoc</string>
    <key>$CBUNDLE.watchkitapp</key><string>Apps Magica AdHoc</string>
  </dict>
  <key>compileBitcode</key><false/>
  <key>stripSwiftSymbols</key><true/>
</dict></plist>
P
  cat > "$CT/project.yml" <<Y
name: Clocky
options:
  deploymentTarget:
    iOS: "15.0"
    watchOS: "11.0"
targets:
  ClockyCompanion:
    type: application
    platform: iOS
    dependencies:
      - target: Clocky
        embed: true
    sources:
      - path: ClockyCompanion
    info:
      path: ClockyCompanion/Info.plist
      properties:
        CFBundleDisplayName: "Clocky"
        CFBundleShortVersionString: "1.0"
        CFBundleVersion: "$NUM"
        UIApplicationSceneManifest: {}
        UILaunchScreen: {}
        ITSAppUsesNonExemptEncryption: false
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: "$CBUNDLE"
        PRODUCT_NAME: ClockyCompanion
        CLANG_ENABLE_OBJC_ARC: NO
        TARGETED_DEVICE_FAMILY: "1,2"
        MARKETING_VERSION: "1.0"
        CURRENT_PROJECT_VERSION: "$NUM"
        CODE_SIGN_STYLE: Manual
        DEVELOPMENT_TEAM: 5S5LGDW32A
        CODE_SIGN_IDENTITY: "Apple Distribution"
        PROVISIONING_PROFILE_SPECIFIER: "Apps Magica AdHoc"
  Clocky:
    type: application
    platform: watchOS
    sources:
      - path: Clocky
        excludes:
          - "Info.plist"
    dependencies:
      - framework: NanoTimeKit.xcframework
        embed: false
      - framework: PepperUICore.xcframework
        embed: false
      - framework: _ClockKitPrivate.xcframework
        embed: false
      - framework: _UIKitPrivate.xcframework
        embed: false
      - framework: _WatchKitPrivate.xcframework
        embed: false
    info:
      path: Clocky/GenInfo.plist
      properties:
        CFBundleDisplayName: "Clocky"
        CFBundleShortVersionString: "1.0"
        CFBundleVersion: "$NUM"
        WKApplication: true
        WKCompanionAppBundleIdentifier: "$CBUNDLE"
        WKSupportsAlwaysOnDisplay: true
        NSMotionUsageDescription: "Mostra informacoes de atividade nos mostradores."
        UIApplicationSceneManifest: {}
        UILaunchScreen: {}
        ITSAppUsesNonExemptEncryption: false
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: "$CBUNDLE.watchkitapp"
        PRODUCT_NAME: Clocky
        CLANG_ENABLE_OBJC_ARC: NO
        TARGETED_DEVICE_FAMILY: "4"
        WATCHOS_DEPLOYMENT_TARGET: "11.0"
        MARKETING_VERSION: "1.0"
        CURRENT_PROJECT_VERSION: "$NUM"
        CODE_SIGN_STYLE: Manual
        DEVELOPMENT_TEAM: 5S5LGDW32A
        CODE_SIGN_IDENTITY: "Apple Distribution"
        PROVISIONING_PROFILE_SPECIFIER: "Apps Magica AdHoc"
Y
  rm -rf "$CT/Clocky.xcodeproj"
  if ( cd "$CT" && xcodegen generate \
    && xcodebuild -project Clocky.xcodeproj -scheme ClockyCompanion -configuration Release \
         -destination 'generic/platform=iOS' -archivePath "$CT/Clocky.xcarchive" archive \
    && xcodebuild -exportArchive -archivePath "$CT/Clocky.xcarchive" \
         -exportOptionsPlist "$CT/ExportOptions.plist" -exportPath "$CT/saida" ) \
     && ls "$CT"/saida/*.ipa >/dev/null 2>&1; then
    mkdir -p site/clocky
    cp "$CT"/saida/*.ipa "site/clocky/clocky.ipa"
    cp clocky-src/icone.png "site/clocky/icone.png"
    cat > "site/clocky/manifest.plist" <<M
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>items</key><array><dict>
  <key>assets</key><array>
    <dict><key>kind</key><string>software-package</string><key>url</key><string>$PAGINA/clocky/clocky.ipa</string></dict>
    <dict><key>kind</key><string>display-image</string><key>url</key><string>$PAGINA/clocky/icone.png</string></dict>
    <dict><key>kind</key><string>full-size-image</string><key>url</key><string>$PAGINA/clocky/icone.png</string></dict>
  </array>
  <key>metadata</key><dict>
    <key>bundle-identifier</key><string>$CBUNDLE</string>
    <key>bundle-version</key><string>1.0</string>
    <key>kind</key><string>software</string>
    <key>title</key><string>Clocky</string>
  </dict>
</dict></array></dict></plist>
M
    LINKS="$LINKS<a class=\"app\" href=\"itms-services://?action=download-manifest&amp;url=$PAGINA/clocky/manifest.plist\"><img src=\"clocky/icone.png\" alt=\"\"><span><b>Clocky</b><small>Toque para instalar ou atualizar</small></span></a>"
  else
    echo "::warning::Clocky nao compilou nesta montagem; os outros apps seguem normais"
  fi
  echo "::endgroup::"
fi

# sites simples (sem app de iPhone), ex.: sites/w = enciclopédia Wikipeido
[ -d sites ] && cp -R sites/. site/ || true
cp scripts/icone-pagina.png site/apple-touch-icon.png   # ícone do atalho da página na Tela de Início
DATA="$(TZ=America/Sao_Paulo date '+%d/%m/%Y %H:%M')"
cat > site/index.html <<H
<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Apps de Mágica</title>
<link rel="apple-touch-icon" href="apple-touch-icon.png">
<meta name="apple-mobile-web-app-title" content="Mágicas">
<style>
body{margin:0;font-family:-apple-system,system-ui,sans-serif;background:#111;color:#fff;padding:28px 18px}
h1{font-size:26px;margin:0 0 6px}p{color:#aaa;margin:0 0 22px;font-size:14px}
.app{display:flex;align-items:center;gap:14px;background:#1e1e22;border-radius:16px;padding:12px;margin-bottom:12px;color:#fff;text-decoration:none}
.app img{width:60px;height:60px;border-radius:14px}.app b{display:block;font-size:18px}.app small{color:#8ab4ff;font-size:14px}
</style></head><body>
<h1>Apps de Mágica</h1><p>Montagem nº $NUM · $DATA</p>
$LINKS
</body></html>
H
