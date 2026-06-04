package net.soupup.minecraft.channelchat;

import com.google.inject.Inject;
import com.velocitypowered.api.command.CommandSource;
import com.velocitypowered.api.command.SimpleCommand;
import com.velocitypowered.api.event.Subscribe;
import com.velocitypowered.api.event.player.PlayerChatEvent;
import com.velocitypowered.api.event.proxy.ProxyInitializeEvent;
import com.velocitypowered.api.plugin.Plugin;
import com.velocitypowered.api.proxy.Player;
import com.velocitypowered.api.proxy.ProxyServer;
import com.velocitypowered.api.proxy.ServerConnection;
import com.velocitypowered.api.proxy.server.RegisteredServer;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.EnumMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Properties;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import net.kyori.adventure.text.Component;
import net.kyori.adventure.text.format.NamedTextColor;

@Plugin(
    id = "channel-chat",
    name = "Channel Chat",
    version = "1.0.0",
    description = "Velocity global/local chat channels",
    url = "https://local/channel-chat",
    authors = {"soupup"})
public final class ChannelChatPlugin {
  private enum Channel {
    GLOBAL("channel.global"),
    LOCAL("channel.local");

    private final String translationKey;

    Channel(String translationKey) {
      this.translationKey = translationKey;
    }
  }

  private enum Language {
    EN_US("en_US"),
    ZH_CN("zh_CN");

    private final String fileName;

    Language(String fileName) {
      this.fileName = fileName;
    }
  }

  private static final Map<Language, Properties> TRANSLATIONS = loadTranslations();

  private final ProxyServer proxy;
  private final Map<UUID, Channel> playerChannels = new ConcurrentHashMap<>();

  @Inject
  public ChannelChatPlugin(ProxyServer proxy) {
    this.proxy = proxy;
  }

  @Subscribe
  public void onProxyInitialize(ProxyInitializeEvent event) {
    proxy.getCommandManager().register("channel", new ChannelCommand());
  }

  @Subscribe
  public void onPlayerChat(PlayerChatEvent event) {
    if (!event.getResult().isAllowed()) {
      return;
    }

    Player player = event.getPlayer();
    Channel channel = playerChannels.getOrDefault(player.getUniqueId(), Channel.GLOBAL);
    Optional<ServerConnection> currentServer = player.getCurrentServer();

    event.setResult(PlayerChatEvent.ChatResult.denied());

    String serverName =
        currentServer
            .map(ServerConnection::getServerInfo)
            .map(info -> info.getName())
            .orElse("unknown");

    if (channel == Channel.LOCAL) {
      currentServer
          .map(ServerConnection::getServer)
          .map(RegisteredServer::getPlayersConnected)
          .ifPresentOrElse(
              players ->
                  players.forEach(
                      target ->
                          target.sendMessage(
                              formatChat(
                                  channel,
                                  serverName,
                                  player.getUsername(),
                                  event.getMessage(),
                                  languageFor(target)))),
              () -> player.sendMessage(Component.text(tr(languageFor(player), "error.no-backend"), NamedTextColor.RED)));
    } else {
      proxy
          .getAllPlayers()
          .forEach(
              target ->
                  target.sendMessage(
                      formatChat(
                          channel,
                          serverName,
                          player.getUsername(),
                          event.getMessage(),
                          languageFor(target))));
    }

    proxy
        .getConsoleCommandSource()
        .sendMessage(formatChat(channel, serverName, player.getUsername(), event.getMessage(), Language.EN_US));
  }

  private static Component formatChat(
      Channel channel, String server, String username, String message, Language language) {
    NamedTextColor channelColor = channel == Channel.GLOBAL ? NamedTextColor.AQUA : NamedTextColor.GREEN;
    String channelLabel = tr(language, channel.translationKey);
    String serverLabel = serverLabel(language, server);

    return Component.text("[", NamedTextColor.DARK_GRAY)
        .append(Component.text(channelLabel, channelColor))
        .append(Component.text("][", NamedTextColor.DARK_GRAY))
        .append(Component.text(serverLabel, NamedTextColor.GOLD))
        .append(Component.text("] ", NamedTextColor.DARK_GRAY))
        .append(Component.text(username, NamedTextColor.WHITE))
        .append(Component.text(": ", NamedTextColor.GRAY))
        .append(Component.text(message, NamedTextColor.WHITE));
  }

  private static Language languageFor(Player player) {
    Locale locale = player.getEffectiveLocale();
    if (locale != null && "zh".equalsIgnoreCase(locale.getLanguage())) {
      return Language.ZH_CN;
    }
    return Language.EN_US;
  }

  private static String serverLabel(Language language, String server) {
    String key = "server." + server.toLowerCase(Locale.ROOT);
    String translated = tr(language, key);
    return key.equals(translated) ? server : translated;
  }

  private static String tr(Language language, String key) {
    String value = property(language, key);
    if (value == null && language != Language.EN_US) {
      value = property(Language.EN_US, key);
    }
    return value == null ? key : value;
  }

  private static String property(Language language, String key) {
    Properties properties = TRANSLATIONS.get(language);
    return properties == null ? null : properties.getProperty(key);
  }

  private static Map<Language, Properties> loadTranslations() {
    Map<Language, Properties> translations = new EnumMap<>(Language.class);

    for (Language language : Language.values()) {
      Properties properties = new Properties();
      String path = "i18n/channel-chat/" + language.fileName + ".properties";

      try (InputStream input = ChannelChatPlugin.class.getClassLoader().getResourceAsStream(path)) {
        if (input != null) {
          properties.load(new InputStreamReader(input, StandardCharsets.UTF_8));
        }
      } catch (IOException ignored) {
        // Missing or malformed translation files should not prevent the proxy from starting.
      }

      translations.put(language, properties);
    }

    return Map.copyOf(translations);
  }

  private final class ChannelCommand implements SimpleCommand {
    @Override
    public void execute(Invocation invocation) {
      CommandSource source = invocation.source();
      if (!(source instanceof Player player)) {
        source.sendMessage(Component.text(tr(Language.EN_US, "error.player-only"), NamedTextColor.RED));
        return;
      }

      String[] args = invocation.arguments();
      if (args.length != 1) {
        showUsage(player);
        return;
      }

      switch (args[0].toLowerCase(Locale.ROOT)) {
        case "global" -> setChannel(player, Channel.GLOBAL);
        case "local" -> setChannel(player, Channel.LOCAL);
        default -> showUsage(player);
      }
    }

    @Override
    public List<String> suggest(Invocation invocation) {
      return List.of("global", "local");
    }

    private void setChannel(Player player, Channel channel) {
      Language language = languageFor(player);
      playerChannels.put(player.getUniqueId(), channel);
      NamedTextColor color = channel == Channel.GLOBAL ? NamedTextColor.AQUA : NamedTextColor.GREEN;
      player.sendMessage(
          Component.text(tr(language, "channel.set.prefix"), NamedTextColor.GRAY)
              .append(Component.text(tr(language, channel.translationKey), color))
              .append(Component.text(tr(language, "channel.set.suffix"), NamedTextColor.GRAY)));
    }

    private void showUsage(Player player) {
      Language language = languageFor(player);
      Channel current = playerChannels.getOrDefault(player.getUniqueId(), Channel.GLOBAL);
      player.sendMessage(
          Component.text(tr(language, "usage.prefix"), NamedTextColor.GRAY)
              .append(Component.text("/channel global", NamedTextColor.AQUA))
              .append(Component.text(tr(language, "usage.separator"), NamedTextColor.GRAY))
              .append(Component.text("/channel local", NamedTextColor.GREEN))
              .append(Component.text(tr(language, "usage.current"), NamedTextColor.GRAY))
              .append(Component.text(tr(language, current.translationKey), NamedTextColor.GRAY)));
    }
  }
}
