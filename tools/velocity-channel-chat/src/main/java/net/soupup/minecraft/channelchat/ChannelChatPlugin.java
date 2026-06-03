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
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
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
    GLOBAL,
    LOCAL
  }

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
    Component message = formatChat(channel, serverName, player.getUsername(), event.getMessage());

    if (channel == Channel.LOCAL) {
      currentServer
          .map(ServerConnection::getServer)
          .map(RegisteredServer::getPlayersConnected)
          .ifPresentOrElse(
              players -> players.forEach(target -> target.sendMessage(message)),
              () -> player.sendMessage(Component.text("You are not connected to a backend server.", NamedTextColor.RED)));
    } else {
      proxy.getAllPlayers().forEach(target -> target.sendMessage(message));
    }

    proxy.getConsoleCommandSource().sendMessage(message);
  }

  private static Component formatChat(Channel channel, String server, String username, String message) {
    NamedTextColor channelColor = channel == Channel.GLOBAL ? NamedTextColor.AQUA : NamedTextColor.GREEN;
    String channelLabel = channel == Channel.GLOBAL ? "Global" : "Local";

    return Component.text("[", NamedTextColor.DARK_GRAY)
        .append(Component.text(channelLabel, channelColor))
        .append(Component.text("][", NamedTextColor.DARK_GRAY))
        .append(Component.text(server, NamedTextColor.GOLD))
        .append(Component.text("] ", NamedTextColor.DARK_GRAY))
        .append(Component.text(username, NamedTextColor.WHITE))
        .append(Component.text(": ", NamedTextColor.GRAY))
        .append(Component.text(message, NamedTextColor.WHITE));
  }

  private final class ChannelCommand implements SimpleCommand {
    @Override
    public void execute(Invocation invocation) {
      CommandSource source = invocation.source();
      if (!(source instanceof Player player)) {
        source.sendMessage(Component.text("Only players can use /channel.", NamedTextColor.RED));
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
      playerChannels.put(player.getUniqueId(), channel);
      String name = channel == Channel.GLOBAL ? "global" : "local";
      NamedTextColor color = channel == Channel.GLOBAL ? NamedTextColor.AQUA : NamedTextColor.GREEN;
      player.sendMessage(
          Component.text("Chat channel set to ", NamedTextColor.GRAY)
              .append(Component.text(name, color))
              .append(Component.text(".", NamedTextColor.GRAY)));
    }

    private void showUsage(Player player) {
      Channel current = playerChannels.getOrDefault(player.getUniqueId(), Channel.GLOBAL);
      String currentName = current == Channel.GLOBAL ? "global" : "local";
      player.sendMessage(
          Component.text("Usage: ", NamedTextColor.GRAY)
              .append(Component.text("/channel global", NamedTextColor.AQUA))
              .append(Component.text(" or ", NamedTextColor.GRAY))
              .append(Component.text("/channel local", NamedTextColor.GREEN))
              .append(Component.text("  Current: " + currentName, NamedTextColor.GRAY)));
    }
  }
}
