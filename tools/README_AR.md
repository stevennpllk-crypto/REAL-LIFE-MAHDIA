# أدوات بيانات العالم المفتوح

## جلب بيانات المهدية من OpenStreetMap

يتطلب Python 3.10 أو أحدث واتصالاً بالإنترنت عند جلب البيانات الحية.

    python tools/fetch_mahdia_osm.py --output world/mahdia_osm.json

يمكن أيضاً تحويل استجابة Overpass محفوظة دون اتصال:

    python tools/fetch_mahdia_osm.py --input overpass-response.json --output world/mahdia_osm.json

نطاق الجلب الافتراضي يغطي المنطقة التجريبية حول إحداثيات المهدية الموجودة في اللعبة. يمكن تخصيصه:

    python tools/fetch_mahdia_osm.py --bbox "35.49,11.02,35.53,11.10" --output world/mahdia_osm.json

الإحداثيات الناتجة أمتار محلية [east,north]. في Godot تتحول إلى Vector3(east, height, -north).

**الترخيص:** بيانات OpenStreetMap تخضع لـ ODbL 1.0. يجب إبقاء نسبة المصدر © OpenStreetMap contributors ظاهرة عند استخدام البيانات في اللعبة أو توزيعها.
