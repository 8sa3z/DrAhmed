{{flutter_js}}
{{flutter_build_config}}

// تحميل محرك العرض من نفس الخادم بدل CDN خارجي (أسرع وأكثر موثوقية لشبكة العيادة)
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: 'canvaskit/',
  },
});
