bool isTornHost(String? host) => host == 'torn.com' || (host ?? '').endsWith('.torn.com');

bool isTornUrl(String? url) => isTornHost(Uri.tryParse(url ?? '')?.host);
