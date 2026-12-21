import 'package:flutter/widgets.dart';

String payinText(BuildContext context, String key) {
  final language = Localizations.localeOf(context).languageCode;
  const values = {
    'operator': ['Opérateur Mobile Money', 'Mobile Money operator', 'Operador de dinero móvil', '移动支付运营商', 'मोबाइल मनी ऑपरेटर'],
    'required': ['Sélectionnez un opérateur.', 'Select an operator.', 'Seleccione un operador.', '请选择运营商。', 'एक ऑपरेटर चुनें।'],
    'choose': ['Choisissez votre opérateur dans votre profil.', 'Choose your operator in your profile.', 'Elija su operador en su perfil.', '请在个人资料中选择运营商。', 'प्रोफ़ाइल में अपना ऑपरेटर चुनें।'],
    'verify': ['Vérifiez votre numéro avant de choisir un opérateur.', 'Verify your number before choosing an operator.', 'Verifique su número antes de elegir un operador.', '选择运营商前请验证号码。', 'ऑपरेटर चुनने से पहले नंबर सत्यापित करें।'],
    'unavailable': ['Indisponible pour votre compte ou corridor.', 'Unavailable for your account or corridor.', 'No disponible para su cuenta o corredor.', '您的账户或汇款线路不可用。', 'आपके खाते या कॉरिडोर के लिए उपलब्ध नहीं है।'],
    'estimate': ['Estimation — taux et frais confirmés par le devis.', 'Estimate — rate and fees confirmed by the quote.', 'Estimación: el presupuesto confirma el tipo y las comisiones.', '预估金额，以报价确认汇率及费用。', 'अनुमान — दर और शुल्क कोटेशन में निश्चित होंगे।'],
  };
  final index = const ['fr', 'en', 'es', 'zh', 'hi'].indexOf(language);
  return values[key]![index < 0 ? 1 : index];
}
