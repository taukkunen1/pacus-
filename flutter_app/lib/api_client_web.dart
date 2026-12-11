import 'package:http/http.dart' as http;
import 'package:http/browser_client.dart';

http.Client createPacusClient(bool useCookies) =>
    BrowserClient()..withCredentials = useCookies;
