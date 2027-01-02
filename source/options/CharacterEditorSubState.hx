package options;

  import flixel.text.FlxText;
  import flixel.util.FlxColor;
  import haxe.Reflect;
  import Std;
  import ClientPrefs;

  class CharacterEditorSubState extends
  class CharacterEditorSubState extends BaseOptionsMenu
  {
      public var chars:Array<String> = [];
      public var input:String = "";

      public function new()
      {
          title = 'Character Editor';
          rpcTitle = 'Character Editor';
          load();

          var nameOpt:Option = new Option('Nome do
  personagem', 'Pasta do personagem (ex: bf)', 'ceName',
  STRING, [], 'ce_name');
          nameOpt.onChange = function() { input =
  Std.string(nameOpt.getValue()); };
          addOption(nameOpt);

          var addOpt:Option = new Option('Adicionar',
  'Adiciona o personagem digitado', 'ceAdd', BOOL, [],
  'ce_add');
          addOpt.onChange = function()
          {
              if (addOpt.getValue() == true)
              {
                  var n:String = input.trim();
                  if (n != '' && chars.indexOf(n) == -1)
  chars.push(n);
                  save();
                  addOpt.setValue(false);
                  input = '';
                  nameOpt.setValue('');
              }
          };
          addOption(addOpt);

          for (c in chars)
          {
              var rm:Option = new Option('Remover: ' + c,
  'Remove da lista', 'ceRm_' + c, BOOL, [], 'ce_rm');
              var cap:String = c;
              rm.onChange = function() { if (rm.getValue()
  == true) { chars.remove(cap); save(); rm.setValue(false);
  } };
              addOption(rm);
          }

          super();
      }

      override public function create():Void
      {
          super.create();
          var txt = new FlxText(20, 160, 0, chars.length ==
  0 ? 'Nenhum personagem.' : chars.join(', '));
          txt.setFormat(null, 18, FlxColor.WHITE, 'left');
          add(txt);
      }

      public function load():Void
      {
          chars = [];
          if (ClientPrefs.data != null &&
  Reflect.hasField(ClientPrefs.data, 'gameplaySettings'))
          {
              var s:Map<String, Dynamic> = cast
  Reflect.field(ClientPrefs.data, 'gameplaySettings'),
  Map<String, Dynamic>;
              if (s.exists('customChars')) chars = cast
  s.get('customChars'), Array<String>;
          }
      }

      public function save():Void
      {
          if (ClientPrefs.data != null &&
  Reflect.hasField(ClientPrefs.data, 'gameplaySettings'))
          {
              var s:Map<String, Dynamic> = cast
  Reflect.field(ClientPrefs.data, 'gameplaySettings'),
  Map<String, Dynamic>;
              s.set('customChars', chars);
              ClientPrefs.saveSettings();
          }
      }
  }
