using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows.Forms;
using Microsoft.Win32;
[assembly: System.Reflection.AssemblyVersion("0.9.4.0")]

namespace WorkRelay {
    internal static class Power {
        internal const uint Continuous=0x80000000, SystemRequired=1;
        [StructLayout(LayoutKind.Sequential)]
        internal struct Status { public byte AC, Flags, Percent, Reserved; public uint Left, Full;
            public bool OnBattery { get { return AC==0 && (Flags&128)==0 && Flags!=255 && Percent<=100; } }
            public bool Known { get { return AC==1 || OnBattery; } }
        }
        [DllImport("kernel32.dll",SetLastError=true)] static extern bool GetSystemPowerStatus(out Status s);
        [DllImport("kernel32.dll",SetLastError=true)] internal static extern uint SetThreadExecutionState(uint flags);
        internal static Status Get() { Status s; return GetSystemPowerStatus(out s) ? s : new Status{AC=255,Flags=255,Percent=255}; }
    }
    internal sealed class RelaySession {
        internal const int ReservePercent=25, BatterySeconds=600;
        readonly Func<double> clock;
        readonly Func<uint,uint> request;
        double deadline, batteryUsed;
        double? batterySince;
        internal bool Active { get; private set; }
        internal RelaySession(Func<double> clock,Func<uint,uint> request) { this.clock=clock; this.request=request; }
        internal static bool Eligible(Power.Status power) {
            return power.Known && (power.AC==1 || (power.OnBattery && power.Percent>ReservePercent));
        }
        internal bool Start(int minutes, Power.Status power) {
            if(Active||minutes<0||minutes>1440||!Eligible(power))return false;
            if(request(Power.Continuous|Power.SystemRequired)==0)return false;
            double now=clock();
            deadline=now+60*(minutes==0?(power.OnBattery?10:30):minutes);
            batteryUsed=0; batterySince=power.OnBattery?(double?)now:null;
            Active=true;return true;
        }
        internal string Tick(Power.Status power) {
            if(!Active)return null;
            if(!Eligible(power)){End();return "power";}
            double now=clock();
            if(power.OnBattery){if(!batterySince.HasValue)batterySince=now;}
            else if(batterySince.HasValue){batteryUsed+=Math.Max(0,now-batterySince.Value);batterySince=null;}
            if(BatteryLeft(now)<=0){End();return "batteryTime";}
            if(now>=deadline){End();return "time";}
            return null;
        }
        double BatteryLeft(double now) {
            return BatterySeconds-batteryUsed-(batterySince.HasValue?Math.Max(0,now-batterySince.Value):0);
        }
        internal int Remaining {
            get {
                if(!Active)return 0;
                double now=clock();
                double left=deadline-now;
                if(batterySince.HasValue)left=Math.Min(left,BatteryLeft(now));
                return (int)Math.Ceiling(Math.Max(0,left));
            }
        }
        internal void End(){if(Active){request(Power.Continuous);Active=false;}}
    }
    internal sealed class Provider {
        internal readonly string Name; readonly string[] Names;
        internal Provider(string title,params string[] names){Name=title;Names=names;}
        internal bool Running() {
            foreach(var name in Names) {
                Process[] ps;
                try { ps=Process.GetProcessesByName(name); } catch(System.ComponentModel.Win32Exception) { continue; }
                try { if(ps.Length>0) return true; } finally { foreach(var p in ps) p.Dispose(); }
            }
            return false;
        }
    }
    internal static class Shape {
        internal static GraphicsPath Rounded(Rectangle r,int radius) {
            var p=new GraphicsPath();int e=Math.Min(radius*2,Math.Min(r.Width,r.Height));
            if(e<2){p.AddRectangle(r);return p;}
            p.AddArc(r.X,r.Y,e,e,180,90);p.AddArc(r.Right-e,r.Y,e,e,270,90);
            p.AddArc(r.Right-e,r.Bottom-e,e,e,0,90);p.AddArc(r.X,r.Bottom-e,e,e,90,90);p.CloseFigure();return p;
        }
    }
    internal enum RelayGlyph { None, Laptop, Ready, Shield, Battery, Info, Moon, Timer, Bell, Check, Chevrons, Refresh }
    internal static class RelayGlyphs {
        internal static void Draw(Graphics g, RelayGlyph glyph, Rectangle box, Color color) {
            if(glyph==RelayGlyph.None||box.Width<1||box.Height<1)return;
            var saved=g.Save();g.TranslateTransform(box.Left,box.Top);g.ScaleTransform(box.Width/24f,box.Height/24f);
            g.SmoothingMode=SmoothingMode.AntiAlias;
            using(var p=new Pen(color,1.7f))using(var b=new SolidBrush(color)){
                p.StartCap=p.EndCap=LineCap.Round;p.LineJoin=LineJoin.Round;
                switch(glyph){
                    case RelayGlyph.Ready:
                    case RelayGlyph.Laptop:
                        g.DrawLines(p,new[]{new Point(4,18),new Point(4,7),new Point(20,7),new Point(20,18)});
                        g.DrawLine(p,2,19,22,19);
                        if(glyph==RelayGlyph.Ready){
                            g.DrawLine(p,12,3,12,15);g.DrawLines(p,new[]{new Point(9,12),new Point(12,15),new Point(15,12)});
                        }
                        break;
                    case RelayGlyph.Shield:
                        g.DrawPolygon(p,new[]{new Point(5,6),new Point(12,3),new Point(19,6),new Point(18,14),new Point(15,18),new Point(12,21),new Point(9,18),new Point(6,14)});
                        g.DrawLines(p,new[]{new Point(13,7),new Point(10,12),new Point(14,12),new Point(11,17)});break;
                    case RelayGlyph.Battery:
                        g.DrawRectangle(p,3,7,17,10);g.DrawLine(p,22,10,22,14);g.FillRectangle(b,5,9,11,6);break;
                    case RelayGlyph.Info:
                        g.DrawEllipse(p,3,3,18,18);g.FillEllipse(b,11,6,2,2);g.DrawLine(p,12,10,12,16);break;
                    case RelayGlyph.Moon:
                        using(var m=new GraphicsPath()) {
                            m.StartFigure();m.AddBezier(12,3,6,3,3,8,4,14);m.AddBezier(4,14,5,20,11,22,16,20);m.AddBezier(16,20,19,19,20,16,21,13);m.AddBezier(21,13,13,18,8,10,12,3);g.DrawPath(p,m);
                        }break;
                    case RelayGlyph.Timer:
                        g.DrawEllipse(p,4,6,16,16);g.DrawLine(p,10,3,14,3);g.DrawLine(p,12,14,12,10);g.DrawLine(p,12,14,15,15);break;
                    case RelayGlyph.Bell:
                        using(var q=new GraphicsPath()){q.AddBezier(5,17,8,15,5,7,10,5);q.AddBezier(10,5,14,3,18,6,18,12);q.AddBezier(18,12,18,14,18,15,20,17);q.AddLine(20,17,5,17);g.DrawPath(p,q);}g.DrawArc(p,10,17,5,4,0,180);break;
                    case RelayGlyph.Check:
                        g.DrawEllipse(p,2,2,20,20);g.DrawLines(p,new[]{new Point(7,12),new Point(11,16),new Point(17,8)});break;
                    case RelayGlyph.Chevrons:
                        g.DrawLines(p,new[]{new Point(6,9),new Point(12,4),new Point(18,9)});g.DrawLines(p,new[]{new Point(6,15),new Point(12,20),new Point(18,15)});break;
                    case RelayGlyph.Refresh:
                        g.DrawArc(p,4,4,16,16,30,290);g.DrawLines(p,new[]{new Point(18,6),new Point(19,10),new Point(15,10)});break;
                }
            }
            g.Restore(saved);
        }
    }
    internal sealed class GlyphView : Control {
        internal RelayGlyph Symbol; internal Color Ink;
        internal GlyphView(){SetStyle(ControlStyles.SupportsTransparentBackColor,true);BackColor=Color.Transparent;TabStop=false;}
        protected override void OnPaint(PaintEventArgs e){RelayGlyphs.Draw(e.Graphics,Symbol,ClientRectangle,Ink);}
    }
    internal sealed class Cat : Control {
        static readonly Image Mark=Load();
        static Image Load() {
            using(var stream=typeof(Cat).Assembly.GetManifestResourceStream("WorkRelay.Mark.png"))
            using(var img=Image.FromStream(stream))return new Bitmap(img);
        }
        internal Cat(){Width=49;Height=49;DoubleBuffered=true;TabStop=false;}
        protected override void OnPaint(PaintEventArgs e){
            e.Graphics.InterpolationMode=InterpolationMode.HighQualityBicubic;
            e.Graphics.DrawImage(Mark, ClientRectangle);
        }
    }
    internal sealed class RoundedPanel : Panel {
        protected override void OnSizeChanged(EventArgs e) {
            base.OnSizeChanged(e); if(Width<1||Height<1)return;
            using(var path=Shape.Rounded(new Rectangle(0,0,Width,Height),10)) {
                var previous=Region; Region=new Region(path); if(previous!=null)previous.Dispose();
            }
        }
    }
    internal sealed class RelayButton : Button {
        internal bool Picked; internal bool IsTile; internal string Note;
        internal Color Surface, Ink, Subtle, Accent, Unchecked;
        internal Font Detail; internal RelayGlyph Symbol, Trailing;
        internal RelayButton(){FlatStyle=FlatStyle.Flat; FlatAppearance.BorderSize=0; TabStop=true;}
        protected override void OnPaint(PaintEventArgs e) {
            var g=e.Graphics;g.Clear(Parent.BackColor);g.SmoothingMode=SmoothingMode.AntiAlias;
            var rect=new Rectangle(0,0,Width-1,Height-1);
            using(var path=Shape.Rounded(rect,9))using(var brush=new SolidBrush(Surface))g.FillPath(brush,path);
            if(Focused&&ShowFocusCues)using(var path=Shape.Rounded(new Rectangle(2,2,Width-5,Height-5),7))using(var pen=new Pen(Accent,1.5f))g.DrawPath(pen,path);
            if(IsTile) {
                var box=new Rectangle(10,9,16,16);
                using(var path=Shape.Rounded(box,5))using(var brush=new SolidBrush(Picked?Accent:Unchecked))g.FillPath(brush,path);
                if(Picked)using(var pen=new Pen(Color.White,2)){pen.StartCap=LineCap.Round;pen.EndCap=LineCap.Round;
                    g.DrawLines(pen,new[]{new Point(14,17),new Point(17,20),new Point(22,13)});}
                TextRenderer.DrawText(g,Text,Font,new Rectangle(33,6,Width-39,22),Ink,TextFormatFlags.Left|TextFormatFlags.VerticalCenter|TextFormatFlags.EndEllipsis|TextFormatFlags.NoPrefix);
                TextRenderer.DrawText(g,Note??"",Detail??Font,new Rectangle(33,27,Width-39,16),Subtle,TextFormatFlags.Left|TextFormatFlags.VerticalCenter|TextFormatFlags.EndEllipsis|TextFormatFlags.NoPrefix);
            } else {
                var color=Enabled?Ink:Subtle;
                if(Symbol!=RelayGlyph.None)RelayGlyphs.Draw(g,Symbol,new Rectangle(9,(Height-15)/2,15,15),color);
                if(Trailing!=RelayGlyph.None)RelayGlyphs.Draw(g,Trailing,new Rectangle(Width-25,(Height-13)/2,13,13),color);
                var left=Symbol==RelayGlyph.None?0:22;var right=Trailing==RelayGlyph.None?0:24;
                TextRenderer.DrawText(g,Text,Font,new Rectangle(left,0,Math.Max(1,rect.Width-left-right),rect.Height),color,TextFormatFlags.HorizontalCenter|TextFormatFlags.VerticalCenter|TextFormatFlags.EndEllipsis|TextFormatFlags.NoPrefix);
            }
        }
    }
    internal sealed class RelayWindow:Form {
        static readonly Provider[] Providers={
            new Provider("T3 Code","T3 Code","T3 Code (Beta)","t3"),
            new Provider("OpenAI Codex","codex"),
            new Provider("ChatGPT","ChatGPT"),
            new Provider("Claude / Claude Code","claude"),
            new Provider("Gemini / Gemini CLI","gemini"),
            new Provider("OpenCode","opencode"),
            new Provider("Cursor","Cursor"),
            new Provider("Windsurf","Windsurf"),
            new Provider("GitHub Copilot","Code","Code - Insiders"),
            new Provider("Zed","zed"),
            new Provider("Perplexity","Perplexity"),
            new Provider("Grok","Grok"),
            new Provider("Ollama","ollama","ollama app"),
            new Provider("LM Studio","LM Studio") };
        readonly bool preview; readonly Font title=new Font("Segoe UI",20,FontStyle.Bold),
            body=new Font("Segoe UI",10), sub=new Font("Segoe UI",9), heading=new Font("Segoe UI",11,FontStyle.Bold);
        readonly HashSet<string> picked=new HashSet<string>();
        readonly List<string> custom=new List<string>();
        readonly System.Windows.Forms.Timer timer=new System.Windows.Forms.Timer();
        readonly RelaySession session;
        readonly string file;
        FlowLayoutPanel content; Label status,powerLine,sessionLine,lidLine,protectedLine; Panel rows; Button action, durationPicker; Label selectedCount; bool customTab, done;
        NotifyIcon tray; bool setup=true,dark=true,tr=true,notices,exiting; int duration=0,ticks;
        string lastReason=""; readonly Color blue=Color.FromArgb(10,146,248);
        internal RelayWindow(bool preview, bool showSetup, bool darkOverride, bool trOverride) {
            this.preview=preview;
            file=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"WorkRelay","preferences-v1.txt");
            session=new RelaySession(()=>Stopwatch.GetTimestamp()/(double)Stopwatch.Frequency,Power.SetThreadExecutionState);
            if(!preview) ReadPrefs(); else { picked.Add("T3 Code");custom.Add("Zen");setup=showSetup;dark=darkOverride;tr=trOverride; }
            Text="WorkRelay"; Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath); Size=new Size(577,787); MinimumSize=new Size(522,625); StartPosition=FormStartPosition.CenterScreen;
            AutoScaleMode=AutoScaleMode.Dpi; DoubleBuffered=true;
            Build();
            if(!preview) {
                tray=new NotifyIcon{Icon=Icon ?? SystemIcons.Application,Text="WorkRelay",Visible=true,ContextMenuStrip=new ContextMenuStrip()};
                tray.ContextMenuStrip.Items.Add("WorkRelay",null,delegate{Show();WindowState=FormWindowState.Normal;Activate();});
                tray.ContextMenuStrip.Items.Add("Exit / Çıkış",null,delegate{Close();});
                tray.DoubleClick += delegate{Show();WindowState=FormWindowState.Normal;Activate();};
                timer.Interval=1000; timer.Tick+=delegate{ UpdateLive(false); };timer.Start();SystemEvents.PowerModeChanged+=PowerChanged;
            }
        }
        string L(string a,string b){return tr?a:b;}
        Color Bg {get{return dark?Color.FromArgb(5,5,6):Color.FromArgb(246,246,247);}}
        Color Card {get{return dark?Color.FromArgb(28,28,29):Color.FromArgb(234,234,237);}}
        Color Ink {get{return dark?Color.FromArgb(226,226,228):Color.FromArgb(31,32,36);}}
        Color Muted {get{return dark?Color.FromArgb(155,155,159):Color.FromArgb(83,84,91);}}
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd,int attr,ref int value,int bytes);
        void CaptionTheme() {
            if(!IsHandleCreated)return;
            try {int value=dark?1:0;DwmSetWindowAttribute(Handle,20,ref value,4);}catch(DllNotFoundException){}catch(EntryPointNotFoundException){}
        }
        protected override void OnHandleCreated(EventArgs e){base.OnHandleCreated(e); CaptionTheme();}
        Panel Strip(int size) {
            var p=new Panel{Height=size,BackColor=Bg,Margin=new Padding(0,0,0,12)};
            content.Controls.Add(p);return p;
        }
        void Build() {
            SuspendLayout(); while(Controls.Count!=0)Controls[0].Dispose(); BackColor=Bg; ForeColor=Ink;CaptionTheme();
            content=new FlowLayoutPanel{Dock=DockStyle.Fill,FlowDirection=FlowDirection.TopDown,WrapContents=false,
                AutoScroll=true,Padding=new Padding(24,20,24,10),BackColor=Bg};
            Controls.Add(content); content.SizeChanged+=delegate{Fit();};
            if(done){DonePage();}else{
                Panel h=Strip(54);var mark=new Cat{Location=new Point(0,0),BackColor=Bg};h.Controls.Add(mark);
                Put(h,setup?L("AI araçlarını seç","Choose your AI tools"):"WorkRelay",title,Ink,61,1,420,32);
                Put(h,setup?L("Birden çok araç seçebilirsin.","Select one or more tools."):L("Windows beta","Windows beta"),body,Muted,61,34,420,20);
                if(setup)SetupPage();else SettingsPage();
            }
            Fit(); ResumeLayout(true); UpdateLive(true);
        }
        void Fit(){if(content==null)return;int w=Math.Max(380,content.ClientSize.Width-50-(content.VerticalScroll.Visible?18:0));foreach(Control c in content.Controls)c.Width=w;}
        Panel CardBox(int height) {
            var c=new RoundedPanel{Height=height,BackColor=Card,Margin=new Padding(0,0,0,12)};
            content.Controls.Add(c);return c;
        }
        Label Put(Control p,string text,Font font,Color color,int x,int y,int w,int h) {
            var c=new Label{Text=text,Font=font,ForeColor=color,Location=new Point(x,y),Size=new Size(w,h),AutoEllipsis=true};
            p.Controls.Add(c);return c;
        }
        RelayButton Btn(Control p,string text,int x,int y,int w,Action click,bool primary) {
            var b=new RelayButton{Text=text,Size=new Size(w,29),Location=new Point(x,y),Font=body,Ink=primary?Color.White:Ink,
                Surface=primary?blue:Card,Accent=blue,Subtle=Muted};
            b.Click+=delegate{click();};p.Controls.Add(b);return b;
        }
        void SetupPage() {
            var tabs=CardBox(37);
            var a=Btn(tabs,L("Popüler araçlar","Popular tools"),4,4,220,delegate{customTab=false;Build();},false);
            var b=Btn(tabs,L("Kendi aracın","Your tool"),230,4,220,delegate{customTab=true;Build();},false);
            a.Surface=customTab?Card:Bg;b.Surface=customTab?Bg:Card;
            tabs.Resize+=delegate{int w=(tabs.Width-12)/2;a.Width=Math.Max(1,w);b.Left=8+w;b.Width=Math.Max(1,w);};
            if(!customTab){
                var grid=Strip(392);var tiles=new List<RelayButton>();
                for(int i=0;i<Providers.Length;i++){
                    var provider=Providers[i];var tile=new RelayButton { Text=provider.Name,Font=heading,Detail=sub,Height=48,
                        Ink=Ink,Surface=Card,Subtle=Muted,Unchecked=dark?Color.FromArgb(49,49,51):Color.FromArgb(207,207,211),
                        Accent=blue,IsTile=true,Picked=picked.Contains(provider.Name),Note=ProviderNote(provider.Name),
                        AccessibleName=provider.Name,AccessibleDescription=picked.Contains(provider.Name)?L("Seçili","Selected"):L("Seçili değil","Not selected") };
                    tile.Click+=delegate{
                        if(!picked.Add(provider.Name))picked.Remove(provider.Name);
                        tile.Picked=picked.Contains(provider.Name);
                        tile.AccessibleDescription=tile.Picked?L("Seçili","Selected"):L("Seçili değil","Not selected");
                        tile.Invalidate();RefreshSelected();};
                    tiles.Add(tile);grid.Controls.Add(tile);
                }
                grid.Resize+=delegate{int w=(grid.Width-8)/2;for(int i=0;i<tiles.Count;i++){tiles[i].SetBounds((i%2)*(w+8),(i/2)*55,Math.Max(1,w),48);}};
            }else{
                var customBox=CardBox(Math.Min(392,115+custom.Count*27));
                Put(customBox,L("Web aracı için tarayıcını, diğerleri için uygulamayı ekle.","Add your browser for web tools, or the app for other tools."),sub,Muted,12,9,440,41);
                Btn(customBox,L("Uygulama veya tarayıcı ekle…","Add app or browser…"),12,55,220,SelectCustom,false);
                int y=90;
                foreach(var name in custom.ToArray()){
                    Put(customBox,name,body,Ink,14,y,300,25);
                    Btn(customBox,L("Kaldır","Remove"),330,y,95,delegate{custom.Remove(name);Build();},false);
                    y+=27;
                }
            }
            Options(true);
            var foot=Strip(42);var finish=Btn(foot,L("Bitir","Finish"),350,5,110,delegate{
                setup=false;done=true;SavePrefs();Build();},true);
            foot.Resize+=delegate{finish.Left=foot.Width-finish.Width;};
            selectedCount=Put(foot,"",sub,Muted,0,12,300,24);RefreshSelected();
            AcceptButton=finish;
        }
        internal void TestSetupFlow(){
            StartPosition=FormStartPosition.Manual; Location=new Point(-12000,-12000); ShowInTaskbar=false; Show(); Application.DoEvents();
            if(!setup || selectedCount==null)throw new InvalidOperationException("Setup missing");
            var tile=content.Controls.OfType<Panel>().SelectMany(x=>x.Controls.OfType<RelayButton>()).First(x=>x.IsTile);
            bool prior=tile.Picked; tile.PerformClick();if(tile.Picked==prior)throw new InvalidOperationException("Tool selection");
            AcceptButton.PerformClick();Application.DoEvents();
            if(!done)throw new InvalidOperationException("Completion screen missing");
            AcceptButton.PerformClick();Application.DoEvents();
            if(done||setup||action==null)throw new InvalidOperationException("Settings screen missing");
        }
        void AddIcon(Control p, RelayGlyph glyph, int x, int y, int size, Color color) {
            p.Controls.Add(new GlyphView{Symbol=glyph,Ink=color,Location=new Point(x,y),Size=new Size(size,size)});
        }
        void RefreshSelected(){if(selectedCount!=null&&!selectedCount.IsDisposed)selectedCount.Text=L("Seçilen: ","Selected: ")+(picked.Count+custom.Count);}
        string ProviderNote(string name) {
            if(name=="T3 Code")return L("Yerel sunucu veya web","Local server or web");
            if(name=="Ollama"||name=="LM Studio")return L("Yerel model","Local model");
            if(name=="Grok")return "Web";
            if(name.StartsWith("Gemini"))return L("Web veya CLI","Web or CLI");
            if(name=="GitHub Copilot")return L("VS Code veya CLI","VS Code or CLI");
            if(name=="ChatGPT"||name=="Perplexity")return L("Windows uygulaması veya web","Windows app or web");
            if(name=="Cursor"||name=="Windsurf"||name=="Zed")return L("Windows uygulaması","Windows app");
            return L("Windows uygulaması veya CLI","Windows app or CLI");
        }
        void DonePage() {
            var box=Strip(380);
            var gem=new GlyphView{Symbol=RelayGlyph.Check,Ink=Color.FromArgb(46,180,103),Location=new Point(210,65),Size=new Size(64,64)};box.Controls.Add(gem);
            var h=Put(box,L("Kurulum tamamlandı","Setup complete"),title,Ink,0,146,470,44);
            var detail=Put(box,(picked.Count+custom.Count)==0?L("Ayarlar kaydedildi. Araç seçilmedi.","Settings saved. No tools selected."):L("Seçilen araç: ","Tools selected: ")+(picked.Count+custom.Count)+L(". Oturum başlamadı.",". Session not started."),body,Muted,0,198,470,44);
            h.TextAlign=detail.TextAlign=ContentAlignment.MiddleCenter;
            var ok=Btn(box,L("Tamam","Done"),210,253,112,delegate{done=false;Build();},true);
            box.Resize+=delegate{gem.Left=(box.Width-gem.Width)/2;h.Width=detail.Width=box.Width;ok.Left=(box.Width-ok.Width)/2;};
            AcceptButton=ok;
        }
        void SelectCustom() {
            using(var pick=new OpenFileDialog{Filter="Windows application (*.exe)|*.exe",CheckFileExists=true,Multiselect=false}) {
                if(pick.ShowDialog(this)!=DialogResult.OK)return;
                var name=Path.GetFileNameWithoutExtension(pick.FileName);
                if(name.Length<=80&&name.All(c=>!Char.IsControl(c)&&c!='|'&&c!='=')&&!custom.Contains(name)&&custom.Count<20)
                    custom.Add(name);
                Build();
            }
        }
        string DurationText(int value){
            return value==0?L("Otomatik","Automatic"):(value<60?value+L(" dk"," min"):value/60+L(" sa"," h"));
        }
        void Options(bool first) {
            var p=first?Strip(114):CardBox(118);
            int x=first?0:13;
            AddIcon(p,RelayGlyph.Timer,x,9,16,Muted);
            Put(p,L("Oturum süresi","Session duration"),body,Ink,x+20,8,104,24);
            durationPicker=Btn(p,DurationText(duration),138,4,119,delegate {
                var menu=new ContextMenuStrip{BackColor=Card,ForeColor=Ink,ShowImageMargin=false};
                var choices=new[]{0,1,5,10,15,30,45}.Concat(Enumerable.Range(1,24).Select(i=>i*60));
                foreach(var n in choices) {int choice=n;menu.Items.Add(DurationText(choice),null,delegate{
                    duration=choice;durationPicker.Text=DurationText(choice);durationPicker.Invalidate();if(!first)SavePrefs();
                });}
                menu.Closed+=delegate{menu.Dispose();}; menu.Show(durationPicker,new Point(0,durationPicker.Height));
            },false);
            durationPicker.Enabled=!session.Active;((RelayButton)durationPicker).Trailing=RelayGlyph.Chevrons;
            Btn(p,L("Tema: ","Theme: ")+(dark?L("Siyah","Black"):L("Beyaz","White")),x,41,150,delegate{dark=!dark;if(!first)SavePrefs();Build();},false).Trailing=RelayGlyph.Chevrons;
            var lang=Btn(p,L("Dil: ","Language: ")+(tr?"Türkçe":"English"),190,41,126,delegate{tr=!tr;if(!first)SavePrefs();Build();},false);
            lang.Trailing=RelayGlyph.Chevrons;var notify=Btn(p,(notices?"✓  ":"")+L("Bildirim","Notification"),328,4,119,delegate{notices=!notices;if(!first)SavePrefs();Build();},false);
            notify.Symbol=RelayGlyph.Bell;p.Resize+=delegate{if(first){lang.Left=p.Width-lang.Width;notify.Left=p.Width-notify.Width;}};
            Put(p,first?L("Pilde en fazla 10 dk. %25’e gelince oturum biter.","On battery: up to 10 min. Sessions stop at 25%."):L("Otomatik: Adaptörde 30 dk. Pil sınırı: 10 dk / %25.","Automatic: 30 min on AC. Battery limit: 10 min / 25%."),sub,Muted,x,82,465,24);
        }
        void SettingsPage() {
            var p=CardBox(155);
            AddIcon(p,RelayGlyph.Ready,13,12,18,Ink);Put(p,L("Yola çıkmaya hazır mı?","Ready to go?"),heading,Ink,38,9,430,26);
            AddIcon(p,RelayGlyph.Shield,13,43,16,Muted);protectedLine=Put(p,"",body,Ink,38,40,420,22);
            AddIcon(p,RelayGlyph.Battery,13,67,16,Muted);powerLine=Put(p,"",body,Ink,38,64,420,22);
            AddIcon(p,RelayGlyph.Laptop,13,91,16,Muted);
            Put(p,L("Kapak: doğrulanmadı","Lid: not verified"),body,Ink,38,88,420,24);
            AddIcon(p,RelayGlyph.Info,13,120,15,Muted);lidLine=Put(p,"",sub,Muted,38,118,420,27);
            var focus=CardBox(45);AddIcon(focus,RelayGlyph.Moon,13,13,17,Muted);sessionLine=Put(focus,"",body,Ink,38,12,420,25);
            rows=CardBox(155);
            Options(false);
            var f=CardBox(89);
            status=Put(f,"",sub,Muted,13,8,449,24);
            action=Btn(f,"",13,38,172,delegate{
                if(session.Active){session.End();Ended("manual");}
                else { lastReason=session.Start(duration,Power.Get())?"":"start"; }
                UpdateLive(true);}, true);
            Btn(f,L("Araçları değiştir…","Change tools…"),198,38,174,delegate{if(session.Active)return;setup=true;Build();},false);
            var refresh=Btn(f,"",386,38,36,delegate{UpdateLive(true);},false);
            refresh.Symbol=RelayGlyph.Refresh;refresh.AccessibleName=L("Durumu yenile","Refresh status");
        }
        void Ended(string reason) {
            lastReason=reason;
            if(notices&&tray!=null)tray.ShowBalloonTip(3000,"WorkRelay",Reason(),ToolTipIcon.Info);
        }
        string Reason() {
            switch(lastReason) {
                case "manual":return L("Oturum bitirildi.","Session ended.");
                case "sleep":return L("Windows uyudu. Oturum sona erdi.","Windows slept. Session ended.");
                case "power":return L("Pil %25’e ulaştı veya güç durumu bilinmiyor.","Battery reached 25% or power is unknown.");
                case "batteryTime":return L("10 dakikalık pil sınırı doldu.","The 10-minute battery limit was reached.");
                case "time":return L("Oturum süresi doldu.","Session time expired.");
                case "start":return L("Windows güç isteğini kabul etmedi.","Windows did not accept the power request.");
                default:return "";
            }
        }
        void PowerChanged(object sender, PowerModeChangedEventArgs e) {
            if(exiting||!IsHandleCreated||IsDisposed)return;
            try { BeginInvoke(new Action(delegate{
                if((e.Mode==PowerModes.Suspend||e.Mode==PowerModes.Resume)&&session.Active){session.End();Ended("sleep");}
                UpdateLive(true);})); } catch(InvalidOperationException){}
        }
        void UpdateLive(bool refresh) {
            var q=preview?new Power.Status{AC=1,Percent=100}:Power.Get();
            if(!preview) { string ended=session.Tick(q);if(ended!=null)Ended(ended); timer.Interval=session.Active?1000:5000; }
            if(setup||done)return;
            if(powerLine==null||sessionLine==null||lidLine==null)return;
            powerLine.Text=L("Güç: ","Power: ")+(q.AC==1?L("Adaptör","AC power"):(q.OnBattery?L("Pil ","Battery ")+q.Percent+"%":L("Bilinmiyor","Unknown")));
            if(session.Active) sessionLine.Text=L("Oturum: ","Session: ")+String.Format("{0:00}:{1:00}:{2:00}",session.Remaining/3600,session.Remaining/60%60,session.Remaining%60);
            else sessionLine.Text=RelaySession.Eligible(q)?L("Oturum başlatılabilir.","Session can start."):L("Güç uygun değil veya bilinmiyor.","Power is unsuitable or unknown.");
            lidLine.Text=L("Windows uyursa ajan durur.","If Windows sleeps, the agent stops.");
            var selected=picked.Concat(custom).OrderBy(n=>n).ToArray();
            protectedLine.Text=selected.Length==0?L("Araç seçilmedi","No tools selected"):L("Seçilen araçlar: ","Selected tools: ")+String.Join(" · ",selected);
            action.Text=session.Active?L("Oturumu bitir","End session"):L("Oturumu başlat","Start session");
            action.Enabled=session.Active||RelaySession.Eligible(q);durationPicker.Enabled=!session.Active;((RelayButton)durationPicker).Trailing=RelayGlyph.Chevrons;status.Text=Reason();
            if(refresh || (Visible && WindowState!=FormWindowState.Minimized && ++ticks%(session.Active?8:2)==0))DrawRows();
        }
        void DrawRows(){
            rows.SuspendLayout(); while(rows.Controls.Count!=0)rows.Controls[0].Dispose();
            Put(rows,L("Canlı uygulamalar","Live apps"),heading,Ink,13,8,460,24);
            int y=34;int count=0;
            var names=Providers.Where(p=>picked.Contains(p.Name)).Concat(custom.Select(n=>new Provider(n,n)));
            foreach(var p in names) {
                bool running=preview?p.Name=="T3 Code":p.Running();
                Put(rows,p.Name,body,Ink,13,y,245,23);
                Put(rows,running?L("Çalışıyor","Running"):L("Açık değil","Not running"),sub,running?blue:Muted,264,y+2,203,21);
                y+=24;count++;
            }
            if(count==0){Put(rows,L("Araç seçilmedi.","No tools selected."),sub,Muted,13,y,430,24);y+=24;}
            Put(rows,L("Windows’ta diğer uygulamalar duraklatılmaz.","Other apps aren’t paused on Windows."),sub,Muted,13,y+6,436,26);
            rows.Height=y+39;rows.ResumeLayout();
        }
        void ReadPrefs() {
            try {
                if(!File.Exists(file))return;
                foreach(var line in File.ReadAllLines(file).Take(40)) {
                    var parts=line.Split(new[]{'='},2);if(parts.Length!=2)continue;
                    var value=parts[1];int d;
                    switch(parts[0]){
                        case "setup":setup=value!="done";break;
                        case "dark":dark=value!="no";break;
                        case "tr":tr=value!="no";break;
                        case "notices":notices=value=="yes";break;
                        case "duration":if(Int32.TryParse(value,out d)&&d>=0&&d<=1440)duration=d;break;
                        case "preset":if(Providers.Any(p=>p.Name==value))picked.Add(value);break;
                        case "app":if(value.Length>0&&value.Length<=80&&!value.Any(Char.IsControl)&&custom.Count<20)custom.Add(value);break;
                    }
                }
            }catch(IOException){}catch(UnauthorizedAccessException){}
        }
        void SavePrefs() {
            if(preview)return;
            var values=new List<string>{"setup="+(setup?"pending":"done"),"dark="+(dark?"yes":"no"),
                "tr="+(tr?"yes":"no"),"notices="+(notices?"yes":"no"),"duration="+duration};
            values.AddRange(picked.Select(x=>"preset="+x));values.AddRange(custom.Select(x=>"app="+x));
            try {Directory.CreateDirectory(Path.GetDirectoryName(file));File.WriteAllLines(file,values);}
            catch(IOException){}catch(UnauthorizedAccessException){}
        }
        protected override void OnFormClosed(FormClosedEventArgs e) {
            exiting=true;timer.Stop();timer.Dispose();session.End();
            if(!preview)SystemEvents.PowerModeChanged-=PowerChanged;
            if(tray!=null){tray.Visible=false;tray.Dispose();}
            base.OnFormClosed(e);
        }
    }
    internal static class Program {
        static void Check(bool ok,string why){if(!ok)throw new InvalidOperationException(why);}
        static void Test() {
            var ac=new Power.Status{AC=1,Flags=128,Percent=255};
            var battery=new Power.Status{AC=0,Flags=1,Percent=26};
            var reserve=new Power.Status{AC=0,Flags=4,Percent=25};
            var low=new Power.Status{AC=0,Flags=4,Percent=24};
            var unknown=new Power.Status{AC=255,Flags=255,Percent=255};
            var request=new List<uint>();double now=100;
            var s=new RelaySession(()=>now,f=>{request.Add(f);return Power.Continuous;});
            Check(RelaySession.Eligible(ac)&&RelaySession.Eligible(battery)&&!RelaySession.Eligible(reserve)&&!RelaySession.Eligible(low)&&!RelaySession.Eligible(unknown),"Minimum charge");
            Check(!s.Start(-1,ac)&&!s.Start(1441,ac)&&!s.Start(10,reserve),"Validation");
            Check(s.Start(1440,battery)&&s.Remaining==600&&!s.Start(1,ac),"Manual 24h capped to 10 min on battery");
            now+=600;Check(s.Tick(battery)=="batteryTime"&&!s.Active,"Battery budget expiry");
            Check(request.SequenceEqual(new[]{Power.Continuous|Power.SystemRequired,Power.Continuous}),"Balanced OS requests");
            Check(!new RelaySession(()=>now,f=>0).Start(1,ac),"Failed power call");
            Check(s.Start(1440,ac)&&s.Remaining==86400,"AC 24h unchanged");
            now+=10;Check(s.Tick(battery)==null&&s.Remaining==600,"AC to battery");
            now+=240;Check(s.Tick(ac)==null,"AC reconnect");
            now+=300;Check(s.Tick(battery)==null&&s.Remaining==360,"Replug does not reset battery budget");
            now+=360;Check(s.Tick(battery)=="batteryTime","Cumulative battery time expires");
            Check(s.Start(5,battery)&&s.Remaining==300,"Shorter selection respected");
            Check(s.Tick(reserve)=="power"&&!s.Active,"25 percent releases power request");
            Check(s.Start(5,ac)&&s.Tick(unknown)=="power"&&!s.Active,"Unknown power fails closed");
            Check(s.Start(0,ac)&&s.Remaining==1800,"Automatic AC");
            now+=1800;Check(s.Tick(ac)=="time","Automatic AC deadline");
            Check(ProvidersCheck(ac),"Native power API");
        }
        static bool ProvidersCheck(Power.Status ac) {
            var p=Power.Get();return p.AC==0||p.AC==1||p.AC==255;
        }
        [STAThread] static int Main(string[] args) {
            Application.EnableVisualStyles();Application.SetCompatibleTextRenderingDefault(false);
            if(args.Length==1&&args[0]=="--self-test"){try{Test();return 0;}catch{return 2;}}
            if(args.Length==1&&args[0]=="--ui-test"){
                using(var f=new RelayWindow(true,true,true,true)){f.TestSetupFlow();}
                return 0;
            }
            if(args.Length==2&&args[0]=="--native-smoke"){
                string[] result;
                try {
                    Test();var q=Power.Get();var s=new RelaySession(()=>Stopwatch.GetTimestamp()/(double)Stopwatch.Frequency,Power.SetThreadExecutionState);
                    bool started=s.Start(1,q);s.End();
                    Check(started,"OS power assertion");
                    result=new[]{"SELF_TEST=PASS","NATIVE_POWER_REQUEST=PASS","POWER_SOURCE="+(q.AC==1?"AC":(q.OnBattery?"BATTERY":"UNKNOWN")),
                        "BATTERY="+(q.Percent<=100?q.Percent.ToString():"UNAVAILABLE"),"PHYSICAL_LID_TEST=NOT_RUN","FOREIGN_APPS_PAUSED=0"};
                }catch(Exception e){File.WriteAllText(args[1],"ERROR="+e.Message);return 3;}
                File.WriteAllLines(args[1],result);return 0;
            }
            if(args.Length==5&&args[0]=="--render"){
                using(var f=new RelayWindow(true,args[2]=="setup",args[3]=="dark",args[4]=="tr")){
                    f.ClientSize=new Size(560,750); f.StartPosition=FormStartPosition.Manual; f.Location=new Point(-12000,-12000); f.ShowInTaskbar=false; f.Show(); Application.DoEvents();
                    foreach(Control c in f.Controls)c.CreateControl();
                    f.PerformLayout(); f.Refresh(); Application.DoEvents();
                    using(var image=new Bitmap(f.ClientSize.Width,f.ClientSize.Height)){
                        f.DrawToBitmap(image,new Rectangle(Point.Empty,f.ClientSize));
                        image.Save(args[1],System.Drawing.Imaging.ImageFormat.Png);
                    }
                }
                return 0;
            }
            if(args.Length!=0)return 1;
            bool created;
            using(var single=new System.Threading.Mutex(true,@"Local\WorkRelay.Windows.Session.v1",out created)) {
                if(!created)return 0;
                Application.Run(new RelayWindow(false,true,true,true));
            }
            return 0;
        }
    }
}
