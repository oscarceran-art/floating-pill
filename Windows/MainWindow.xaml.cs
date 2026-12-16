using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace FloatingPill
{
    public class Turn { public string role, content; }
    public class Part { public string text, refusal; }
    public class Item { public Part[] content; }
    public class Result { public Item[] output; public Error error; }
    public class Error { public string message; }

    public partial class MainWindow : Window
    {
        static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        static readonly HttpClient Client = new HttpClient { Timeout = TimeSpan.FromMinutes(4) };
        static readonly string Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "FloatingPill");
        static readonly string Config = Path.Combine(Folder, "settings");
        static readonly string Log = Path.Combine(Folder, "history");
        List<List<Turn>> chats = new List<List<Turn>>();
        List<Turn> current = new List<Turn>();
        string key = "", model = "gpt-6-luna";
        bool busy;

        [STAThread]
        public static int Main(string[] args)
        {
            var app = new Application();
            if (args.Contains("--check"))
            {
                try
                {
                    var test = new MainWindow(true);
                    test.Show();
                    test.ShowCard(test.Reply, "Test");
                    test.UpdateLayout();
                    test.Close();
                    return Parse(@"{""output"":[{""content"":[{""text"":""OK""}]}]}") == "OK" ? 0 : 1;
                }
                catch (Exception ex) { File.WriteAllText("check.log", ex.ToString()); return 1; }
            }
            return app.Run(new MainWindow(false));
        }

        public MainWindow(bool check)
        {
            InitializeComponent();
            var area = SystemParameters.WorkArea;
            Top = area.Top + 5;
            Reply.MaxHeight = Math.Max(120, area.Height - 220);
            SizeChanged += (s,e) => {
                if (e.PreviousSize.Width == 0) Left = area.Left + (area.Width - ActualWidth)/2;
                if (Top + ActualHeight > area.Bottom && Top < area.Bottom && Top >= area.Top)
                    Top = Math.Max(area.Top, area.Bottom - ActualHeight);
            };
            PreviewKeyDown += (s,e) => { if (e.Key == Key.Escape) CloseCard(s,e); };
            if (check) return;
            try
            {
                Directory.CreateDirectory(Folder);
                if (File.Exists(Log)) chats = Load<List<List<Turn>>>(Log);
                if (File.Exists(Config))
                {
                    var pair = Load<string[]>(Config);
                    key = pair[0];
                    model = pair[1];
                }
            }
            catch (Exception ex) { MessageBox.Show(ex.Message, "Could not load local data"); }
            if (key == "") Settings(null,null);
        }

        static T Load<T>(string file) => Json.Deserialize<T>(Encoding.UTF8.GetString(
            ProtectedData.Unprotect(File.ReadAllBytes(file), null, DataProtectionScope.CurrentUser)));

        static void Store(string file, object data)
        {
            try
            {
                File.WriteAllBytes(file, ProtectedData.Protect(Encoding.UTF8.GetBytes(Json.Serialize(data)),
                    null, DataProtectionScope.CurrentUser));
            }
            catch (Exception ex) { MessageBox.Show(ex.Message, "Could not save local data"); }
        }

        void Drag(object sender, MouseButtonEventArgs e) => DragMove();
        void Quit(object sender, RoutedEventArgs e) => Close();
        void UpdateHint(object sender, TextChangedEventArgs e) =>
            Hint.Visibility = Prompt.Text.Length == 0 ? Visibility.Visible : Visibility.Hidden;

        void ShowCard(FrameworkElement panel, string title)
        {
            Heading.Text = title;
            Card.Visibility = Visibility.Visible;
            foreach (var child in new FrameworkElement[]{ Options, Recent, Reply })
                child.Visibility = child == panel ? Visibility.Visible : Visibility.Collapsed;
        }

        void CloseCard(object sender, RoutedEventArgs e)
        {
            if (busy) return;
            Card.Visibility = Visibility.Collapsed;
            current = new List<Turn>();
            Hint.Text = "Ask anything…";
            Prompt.Focus();
        }

        void Settings(object sender, RoutedEventArgs e)
        {
            if (busy) return;
            KeyBox.Password = key;
            Model.Text = model;
            ShowCard(Options, "Settings");
        }

        void Save(object sender, RoutedEventArgs e)
        {
            key = KeyBox.Password.Trim();
            model = Model.Text.Trim();
            if (model == "") model = "gpt-6-luna";
            Store(Config, new[]{ key, model });
            CloseCard(sender,e);
        }

        void Forget(object sender, RoutedEventArgs e) { KeyBox.Clear(); Save(sender,e); }

        void History(object sender, RoutedEventArgs e)
        {
            if (busy) return;
            Chats.ItemsSource = chats.Select(c => c[0].content.Split('\n')[0]).ToList();
            ShowCard(Recent, chats.Count == 0 ? "No recent chats" : "Recent chats");
        }

        void Clear(object sender, RoutedEventArgs e)
        {
            if (MessageBox.Show("Delete all saved chats?", "Floating Pill", MessageBoxButton.YesNo) != MessageBoxResult.Yes) return;
            chats.Clear();
            Store(Log,chats);
            CloseCard(sender,e);
        }

        void Reopen(object sender, SelectionChangedEventArgs e)
        {
            if (Chats.SelectedIndex < 0) return;
            current = chats[Chats.SelectedIndex];
            Display();
        }

        void Display()
        {
            ShowCard(Reply,"Conversation");
            Reply.Text = string.Join("\n\n", current.Select(t => (t.role == "user" ? "You\n" : "ChatGPT\n") + t.content));
            Reply.ScrollToEnd();
            Hint.Text = "Follow up…";
            Prompt.Focus();
        }

        static string Parse(string body)
        {
            var result = Json.Deserialize<Result>(body);
            if (result.error != null) throw new Exception(result.error.message);
            var answer = string.Join("\n", (result.output ?? new Item[0])
                .SelectMany(i => i.content ?? new Part[0]).Select(p => p.text ?? p.refusal));
            if (string.IsNullOrWhiteSpace(answer)) throw new Exception("No text reply received.");
            return answer;
        }

        void OnEnter(object sender, KeyEventArgs e) { if (e.Key == Key.Enter) Send(sender,e); }

        async void Send(object sender, RoutedEventArgs e)
        {
            if (busy || string.IsNullOrWhiteSpace(Prompt.Text)) return;
            if (key == "") { Settings(sender,e); return; }
            busy = Prompt.IsReadOnly = true;
            ShowCard(Reply,"Thinking…");
            Reply.Text = "";
            var turn = new Turn { role = "user", content = Prompt.Text.Trim() };
            try
            {
                using (var request = new HttpRequestMessage(HttpMethod.Post,"https://api.openai.com/v1/responses"))
                {
                    request.Headers.Authorization = new AuthenticationHeaderValue("Bearer",key);
                    var body = new { model, input = current.Concat(new[]{turn}).ToArray(), store = false };
                    request.Content = new StringContent(Json.Serialize(body), Encoding.UTF8, "application/json");
                    using (var response = await Client.SendAsync(request))
                    {
                        var answer = Parse(await response.Content.ReadAsStringAsync());
                        current.Add(turn);
                        current.Add(new Turn { role = "assistant", content = answer });
                    }
                }
                chats.Remove(current);
                chats.Insert(0,current);
                Store(Log,chats);
                Prompt.Clear();
                Display();
            }
            catch (Exception ex)
            {
                Heading.Text = "Couldn’t send";
                Reply.Text = ex.Message.Replace(key,"[hidden]");
            }
            finally { busy = Prompt.IsReadOnly = false; }
        }
    }
}
