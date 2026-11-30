// SPDX-License-Identifier: GPL-2.0-only
#include <linux/backlight.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/regulator/consumer.h>

#include <drm/display/drm_dsc_helper.h>
#include <drm/drm_connector.h>
#include <drm/drm_mipi_dsi.h>
#include <drm/drm_modes.h>
#include <drm/drm_panel.h>

struct m11a_command {
	u8 type;
	u8 delay_ms;
	u8 length;
	u8 payload[64];
};

#include "panel-xiaomi-m11a-commands.h"

struct m11a_panel {
	struct drm_panel panel;
	struct mipi_dsi_device *dsi;
	struct drm_dsc_config dsc;
	struct gpio_desc *reset;
	struct regulator_bulk_data supplies[3];
};

static int m11a_send(struct m11a_panel *ctx, const struct m11a_command *cmds, size_t count)
{
	for (size_t i = 0; i < count; i++) {
		const struct m11a_command *cmd = &cmds[i];
		struct mipi_dsi_msg msg = {
			.channel = ctx->dsi->channel,
			.type = cmd->type,
			.flags = MIPI_DSI_MSG_USE_LPM,
			.tx_buf = cmd->payload,
			.tx_len = cmd->length,
		};
		ssize_t ret = ctx->dsi->host->ops->transfer(ctx->dsi->host, &msg);

		if (ret < 0)
			return dev_err_probe(&ctx->dsi->dev, ret, "DCS packet %zu failed\n", i);
		if (cmd->delay_ms)
			msleep(cmd->delay_ms);
	}
	return 0;
}

static void m11a_power_off(struct m11a_panel *ctx, int count)
{
	gpiod_set_value_cansleep(ctx->reset, 1);
	while (count) {
		regulator_disable(ctx->supplies[--count].consumer);
		msleep(10);
	}
}

static int m11a_prepare(struct drm_panel *panel)
{
	struct m11a_panel *ctx = container_of(panel, struct m11a_panel, panel);
	struct drm_dsc_picture_parameter_set pps;
	static const int delay_ms[] = { 20, 30, 15 };
	int enabled, ret;

	for (enabled = 0; enabled < ARRAY_SIZE(ctx->supplies); enabled++) {
		ret = regulator_enable(ctx->supplies[enabled].consumer);
		if (ret)
			goto err;
		msleep(delay_ms[enabled]);
	}
	gpiod_set_value_cansleep(ctx->reset, 0);
	usleep_range(11000, 12000);
	gpiod_set_value_cansleep(ctx->reset, 1);
	usleep_range(1000, 2000);
	gpiod_set_value_cansleep(ctx->reset, 0);
	usleep_range(11000, 12000);

	ret = m11a_send(ctx, m11a_on, ARRAY_SIZE(m11a_on));
	if (ret)
		goto err;
	drm_dsc_pps_payload_pack(&pps, &ctx->dsc);
	ret = mipi_dsi_picture_parameter_set(ctx->dsi, &pps);
	if (ret < 0)
		goto err;
	ret = mipi_dsi_compression_mode(ctx->dsi, true);
	if (ret < 0)
		goto err;
	return 0;
err:
	m11a_power_off(ctx, enabled);
	return ret;
}

static int m11a_enable(struct drm_panel *panel)
{
	struct m11a_panel *ctx = container_of(panel, struct m11a_panel, panel);
	struct device *dev = &ctx->dsi->dev;
	u8 mode;
	int ret;

	ret = mipi_dsi_dcs_get_power_mode(ctx->dsi, &mode);
	if (ret)
		dev_warn(dev, "DCS power mode read failed: %d\n", ret);
	else
		dev_info(dev, "DCS power mode: 0x%02x\n", mode);
	return 0;
}

static int m11a_backlight_update(struct backlight_device *backlight)
{
	struct mipi_dsi_device *dsi = bl_get_data(backlight);

	return mipi_dsi_dcs_set_display_brightness_large(dsi,
						       backlight_get_brightness(backlight));
}

static int m11a_backlight_read(struct backlight_device *backlight)
{
	struct mipi_dsi_device *dsi = bl_get_data(backlight);
	u16 brightness;
	int ret;

	if (backlight_is_blank(backlight))
		return 0;
	ret = mipi_dsi_dcs_get_display_brightness_large(dsi, &brightness);
	return ret < 0 ? ret : brightness;
}

static const struct backlight_ops m11a_backlight_ops = {
	.update_status = m11a_backlight_update,
	.get_brightness = m11a_backlight_read,
};

static int m11a_unprepare(struct drm_panel *panel)
{
	struct m11a_panel *ctx = container_of(panel, struct m11a_panel, panel);

	m11a_send(ctx, m11a_off, ARRAY_SIZE(m11a_off));
	m11a_power_off(ctx, ARRAY_SIZE(ctx->supplies));
	return 0;
}

static int m11a_get_modes(struct drm_panel *panel, struct drm_connector *connector)
{
	/* CMD mode HFP represents link transfer overhead for the 1.2 Gbps lane rate. */
	static const struct drm_display_mode mode = {
		.clock = 365021,
		.hdisplay = 1440, .hsync_start = 1860, .hsync_end = 1872, .htotal = 1880,
		.vdisplay = 3200, .vsync_start = 3216, .vsync_end = 3230, .vtotal = 3236,
		.width_mm = 70, .height_mm = 154,
		.type = DRM_MODE_TYPE_DRIVER | DRM_MODE_TYPE_PREFERRED,
	};
	struct drm_display_mode *copy = drm_mode_duplicate(connector->dev, &mode);

	if (!copy)
		return -ENOMEM;
	drm_mode_set_name(copy);
	drm_mode_probed_add(connector, copy);
	connector->display_info.width_mm = mode.width_mm;
	connector->display_info.height_mm = mode.height_mm;
	connector->display_info.bpc = 10;
	return 1;
}

static const struct drm_panel_funcs m11a_funcs = {
	.prepare = m11a_prepare,
	.enable = m11a_enable,
	.unprepare = m11a_unprepare,
	.get_modes = m11a_get_modes,
};

static int m11a_probe(struct mipi_dsi_device *dsi)
{
	struct device *dev = &dsi->dev;
	const struct backlight_properties backlight_props = {
		.type = BACKLIGHT_RAW,
		/* Keep the experimental image in the low part of the stock range. */
		.max_brightness = 128,
		.brightness = 64,
		.power = BACKLIGHT_POWER_OFF,
	};
	struct m11a_panel *ctx;
	int ret;

	ctx = devm_drm_panel_alloc(dev, struct m11a_panel, panel, &m11a_funcs,
				  DRM_MODE_CONNECTOR_DSI);
	if (IS_ERR(ctx))
		return PTR_ERR(ctx);
	ctx->dsi = dsi;
	ctx->panel.prepare_prev_first = true;
	ctx->supplies[0].supply = "vddio";
	ctx->supplies[1].supply = "vddd";
	ctx->supplies[2].supply = "vci";
	ret = devm_regulator_bulk_get(dev, ARRAY_SIZE(ctx->supplies), ctx->supplies);
	if (ret)
		return dev_err_probe(dev, ret, "failed to get panel supplies\n");
	ctx->reset = devm_gpiod_get(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(ctx->reset))
		return dev_err_probe(dev, PTR_ERR(ctx->reset), "failed to get reset GPIO\n");

	dsi->lanes = 4;
	dsi->format = MIPI_DSI_FMT_RGB101010;
	dsi->mode_flags = MIPI_DSI_MODE_LPM;
	dsi->dsc = &ctx->dsc;
	dsi->dsc_slices_per_packet = 2;
	ctx->dsc.dsc_version_major = 1;
	ctx->dsc.dsc_version_minor = 2;
	ctx->dsc.slice_width = 720;
	ctx->dsc.slice_height = 32;
	ctx->dsc.slice_count = 2;
	ctx->dsc.bits_per_component = 10;
	ctx->dsc.bits_per_pixel = 8 << 4;
	ctx->dsc.block_pred_enable = true;
	ret = drm_dsc_setup_rc_params(&ctx->dsc, DRM_DSC_1_2_444);
	if (ret)
		return dev_err_probe(dev, ret, "DSC parameters unavailable\n");
	ctx->panel.backlight = devm_backlight_device_register(dev, "m11a-panel", dev, dsi,
							     &m11a_backlight_ops,
							     &backlight_props);
	if (IS_ERR(ctx->panel.backlight))
		return dev_err_probe(dev, PTR_ERR(ctx->panel.backlight),
				     "failed to register panel backlight\n");
	ret = devm_drm_panel_add(dev, &ctx->panel);
	if (ret)
		return ret;
	return devm_mipi_dsi_attach(dev, dsi);
}

static const struct of_device_id m11a_match[] = {
	{ .compatible = "xiaomi,m11a-42-02-0a" },
	{ }
};
MODULE_DEVICE_TABLE(of, m11a_match);

static struct mipi_dsi_driver m11a_driver = {
	.probe = m11a_probe,
	.driver = { .name = "panel-xiaomi-m11a", .of_match_table = m11a_match },
};
module_mipi_dsi_driver(m11a_driver);
MODULE_DESCRIPTION("Xiaomi M11A 42 02 0A DSI panel bring-up");
MODULE_LICENSE("GPL");
