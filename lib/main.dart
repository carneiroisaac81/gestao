import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

void main() async { 
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AppGeradoIsaacX());
}
  
class AppGeradoIsaacX extends StatelessWidget {
  const AppGeradoIsaacX({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'App IsaacX',
      debugShowCheckedModeBanner: false,
      home: const TelaPrincipal(),
    );
  }
}

class TelaPrincipal extends StatefulWidget {
  const TelaPrincipal({Key? key}) : super(key: key);

  @override
  State<TelaPrincipal> createState() => _TelaPrincipalState();
}

class _TelaPrincipalState extends State<TelaPrincipal> {
  late final WebViewController _controller;

  final String rawJsonScripts = '''{"logica.iscript": "entrada = input()\\nif '|' in entrada:\\n    acao, valor = entrada.split('|', 1)\\n    if acao == 'ir_tela':\\n        print(f'mudar_tela:{valor}')\\n    elif acao == 'nav_interface':\\n        print('mudar_tela:interface')\\n    elif acao == 'salvar_lancamento':\\n        dados = valor.split('|')\\n        if len(dados) == 3:\\n            item_desc = dados[0]\\n            item_val = dados[1]\\n            item_tipo = dados[2]\\n            print(f'info:Lancamento registrado: {item_desc} - R\$ {item_val} ({item_tipo})')\\n    elif acao == 'salvar_categoria':\\n        dados = valor.split('|')", "backend.iserver": "print(\\"\\ud83d\\uddc4\\ufe0f Servidor de Banco de Dados pronto.\\")\\n "}''';
  late final Map<String, dynamic> arquivosLogica;
  String telaAtual = "interface";
  
  final bool isOfflineMode = false;

  @override
  void initState() {
    super.initState();
    arquivosLogica = jsonDecode(rawJsonScripts);
    
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            if (request.url.endsWith('.html') || request.url.contains('file://')) {
              String nomeArquivo = request.url.split('/').last;
              rootBundle.loadString('assets/' + nomeArquivo).then((htmlConteudo) {
                  _controller.loadHtmlString(htmlConteudo, baseUrl: 'https://app.isaacx.com/');
                  telaAtual = nomeArquivo.replaceAll('.html', '');
              });
              return NavigationDecision.prevent; 
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..addJavaScriptChannel(
        'IsaacBridge',
        onMessageReceived: (JavaScriptMessage message) async {
          final dadosRecebidos = message.message;
          print("DEBUG_MENSAGEM_RECEBIDA: $dadosRecebidos");

          try {
            final dadosJson = jsonDecode(dadosRecebidos);
            final String acaoSolicitada = dadosJson['acao'] ?? "padrao";
            final String valorDigitado = dadosJson['valor'] ?? "x";
            final String pacoteCompleto = acaoSolicitada + "|" + valorDigitado;

            if (isOfflineMode) {
                print("Rodando Kotlin Nativo Offline...");
                
            } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('⏳ Processando no Servidor...'),
                    backgroundColor: Colors.blueAccent,
                    duration: Duration(seconds: 2),
                  )
                );
                
                String coordenadaReal = "Localização pendente";
                try {
                  Position pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
                  coordenadaReal = pos.latitude.toString() + ", " + pos.longitude.toString();
                } catch(e) {
                  print("Aviso: GPS não autorizado ou desligado.");
                }

                String scriptAlvo = arquivosLogica.containsKey(telaAtual + ".iscript") ? (telaAtual + ".iscript") : 
                                    (arquivosLogica.containsKey("logica.iscript") ? "logica.iscript" : (arquivosLogica.isNotEmpty ? arquivosLogica.keys.first : ""));

                final url = Uri.parse('https://isaac-studio-engine-94vf.onrender.com/api/v1/compilar');
                final response = await http.post(
                  url,
                  headers: {"Content-Type": "application/json"},
                  body: jsonEncode({
                    "projeto_nome": "AppAPK",
                    "arquivos": arquivosLogica,
                    "executar_ficheiro": scriptAlvo,
                    "input_digitado": pacoteCompleto,
                    "dados_hardware": {"gps": coordenadaReal}
                  }),
                );

                if (response.statusCode == 200) {
                  final dados = jsonDecode(response.body);
                  final linkGrafico = dados['link_grafico'];
                  final String logicaServidor = dados['resultado_terminal'] ?? "";

                      if(logicaServidor.contains("window.desenharRotaNoMapa")) {
                          RegExp exp = RegExp(r'window\.desenharRotaNoMapa\([^)]+\)');
                          var match = exp.firstMatch(logicaServidor);
                          if(match != null) {
                              _controller.runJavaScript(match.group(0)!);
                          }
                      }
                      
                      if (logicaServidor.contains("mudar_tela:")) {
                          RegExp exp = RegExp(r"mudar_tela:([a-zA-Z0-9_-]+)");
                          var match = exp.firstMatch(logicaServidor);
                          if (match != null) {
                              String novaTela = match.group(1)!;
                              telaAtual = novaTela; 
                              print("DEBUG_NAVEGACAO: $novaTela");
                              rootBundle.loadString('assets/' + novaTela + '.html').then((htmlConteudo) {
                                  _controller.loadHtmlString(htmlConteudo, baseUrl: 'https://app.isaacx.com/');

                              }).catchError((e) {
                                  print("ERRO_NAVEGACAO: Arquivo 'assets/$novaTela.html' nao encontrado!");
                              });
                          }
                      }
                      
                      if(logicaServidor.contains("abrir_link:")) {
                          RegExp exp = RegExp(r"abrir_link:(https?://[^\s]+)");
                          var match = exp.firstMatch(logicaServidor);
                          if(match != null) {
                              String urlUniversal = match.group(1)!;
                              launchUrl(Uri.parse(urlUniversal), mode: LaunchMode.externalApplication);
                          }
                      }
                  
                  if (logicaServidor.contains("instalar_pacote:")) {
                       RegExp exp = RegExp(r"instalar_pacote:([a-zA-Z0-9_.-]+)");
                       var match = exp.firstMatch(logicaServidor);
                       if (match != null) {
                            _instalarPacoteRemotamente(match.group(1)!);
                       }
                  }
                                                                             
                  if (linkGrafico != null && linkGrafico != 'Nenhum gráfico gerado') {
                     final timeStamp = DateTime.now().millisecondsSinceEpoch;
                     final urlSemCache = "$linkGrafico?t=$timeStamp";
                     
                     final scriptInjecao = '''
                        var urlImagem = "$urlSemCache";
                        var imgHtml = '<img src="' + urlImagem + '" style="width:100%; height:100%; min-height:200px; object-fit:contain; border-radius:8px;" />';
                        var area = document.getElementById('area_grafico');
                        
                        if(area) {
                          area.innerHTML = imgHtml;
                        } else {
                          var fallback = document.createElement('div');
                          fallback.style.cssText = "background-color: #000000; width: 100%; height: 250px; border-radius: 8px; display: flex; justify-content: center; align-items: center; margin-top: 20px; border: 2px solid red;";
                          fallback.innerHTML = imgHtml;
                          document.body.appendChild(fallback);
                        }
                     ''';
                     _controller.runJavaScript(scriptInjecao);
                     
                     ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('📊 Gráfico renderizado!'), backgroundColor: Colors.green),
                      );
                  } 
                  
                } else {
                  throw Exception('HTTP ${response.statusCode}');
                }
            } 

          } catch (e) {
             print("ERRO_GERACAO: $e");
             ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('❌ Erro: $e'), backgroundColor: Colors.red),
              );
              
             if (e.toString().contains("SocketException") || e.toString().contains("ClientException")) {
                 final scriptOffline = '''
                    document.body.innerHTML = "<div style='font-family:sans-serif; text-align:center; padding:50px; background:#1A2235; color:white; height:100vh; display:flex; flex-direction:column; justify-content:center;'><h2>Sem Conexão</h2><p>Você está offline. Algumas functions em nuvem foram pausadas.</p><button onclick='window.location.reload()' style='padding:15px; border-radius:8px; background:#00E676; border:none; font-weight:bold; margin-top:20px;'>TENTAR RECONECTAR</button></div>";
                 ''';
                 _controller.runJavaScript(scriptOffline);
             }
          }
        },
      );
      
    _carregarInterface();
  }

  Future<void> _carregarInterface() async {
  final String htmlContent = await rootBundle.loadString('assets/interface.html');
  await _controller.loadHtmlString(htmlContent, baseUrl: 'https://app.isaacx.com/');
          
    bool servicoHabilitado = await Geolocator.isLocationServiceEnabled();
    LocationPermission permissao = await Geolocator.checkPermission();
    if (permissao == LocationPermission.denied) {
      permissao = await Geolocator.requestPermission();
    }
    
    if (servicoHabilitado && (permissao == LocationPermission.always || permissao == LocationPermission.whileInUse)) {
      Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 2)
      ).listen((Position pos) {
         _controller.runJavaScript("if(typeof window.atualizarGPSNativo === 'function') { window.atualizarGPSNativo(${pos.latitude}, ${pos.longitude}); }");
      });
    }
  }

  Future<void> _instalarPacoteRemotamente(String pacote) async {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('📦 Baixando dependência automática: $pacote...'), backgroundColor: Colors.blueAccent, duration: const Duration(seconds: 4)));
    try {
      final urlStr = isOfflineMode ? 'http://127.0.0.1:8000/api/v1/pip' : 'https://isaac-studio-engine-94vf.onrender.com/api/v1/pip';
      final response = await http.post(
        Uri.parse(urlStr),
        headers: {"Content-Type": "application/json", "X-API-Key": "admin_master_bypass_token"},
        body: jsonEncode({"pacote": pacote}),
      );
      if (response.statusCode == 200) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('✅ $pacote instalado! Tente a ação novamente.'), backgroundColor: Colors.green));
      else throw Exception("Erro no servidor ao baixar o pacote.");
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('❌ Falha ao instalar $pacote'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: WebViewWidget(controller: _controller),
      ),
    );
  }
}
