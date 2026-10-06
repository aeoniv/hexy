# Hexy
## Descrição Curta
Uma pequena criatura no seu celular que se conecta, aprende e sente com você.

## Descrição Completa
Hexy é uma pequena criatura que vive no seu celular Android. Ela sente o mundo com o movimento, a bússola, a bateria e o microfone do próprio aparelho. A câmera só abre dentro de uma foto compartilhada com outros Hexys. Hexy se conecta diretamente com outros Hexys próximos a ele — não há servidor, nenhuma conta e nenhum roteador no meio. Hexy aprende e ensina habilidades, compartilhadas direto de celular para celular. Uma música que você põe no celular toca no mesmo tempo nos celulares ligados. Hexy mantém seus dados no seu celular.

Hexy é totalmente gratuito, não tem anúncios e não oferece compras no aplicativo. Ele opera inteiramente offline, exceto por um download de modelo necessário quando você solicita, e conexões diretas de celular para celular quando perto de outros Hexys. Não há análises de uso, relatórios de falhas ou contas de usuário.

### O que o Hexy precisa do seu celular, e por quê
Hexy precisa de permissões específicas para funcionar. Você só será solicitado a permiti-las uma vez:
- **Microfone (`RECORD_AUDIO`)**: Necessário para habilidades de som e ações compartilhadas com outros Hexys.
- **Internet (`INTERNET`)**: Necessária exclusivamente para um download único de um modelo. O Hexy não se conecta a nenhum servidor depois disso.
- **Localização e Bluetooth (`ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`, `BLUETOOTH_ADVERTISE`, `BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN`, `BLUETOOTH`, `BLUETOOTH_ADMIN`)**: Exigidos pelo Android para permitir que o Hexy encontre e se conecte com outros Hexys perto de você diretamente via Bluetooth e Google Nearby.
- **Wi-Fi (`ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`, `ACCESS_NETWORK_STATE`, `NEARBY_WIFI_DEVICES`)**: Necessário para habilitar a comunicação direta de celular para celular sem um roteador.
- **Câmera (`CAMERA`)**: O Hexy procura um rosto, o quanto um corpo está em pé e onde está uma mão. A câmera só abre em uma foto compartilhada. O clipe fica no celular e vai só para os celulares dessa foto.
- **Notificações (`POST_NOTIFICATIONS`, `FOREGROUND_SERVICE`)**: Quando você sai do app, o Hexy mostra um aviso, "Hexy is staying nearby", enquanto mantém a conexão com Hexys próximos e lê o movimento e a bússola do celular. Nada do que é lido é enviado.
- **Vibração (`VIBRATE`)**: Usado para gerar pulsos hápticos curtos.
