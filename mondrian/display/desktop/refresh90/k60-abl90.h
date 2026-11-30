/* SPDX-License-Identifier: GPL-2.0-only */
/* Experimental Mondrian bootloader display handoff, included by simpledrm.c. */
#include <linux/delay.h>
#include <linux/iopoll.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <drm/drm_atomic_helper.h>
#include <drm/drm_modes.h>

#define K60_FB_BASE       0xb8000000
#define K60_DPU_BASE      0x0ae00000
#define K60_DSI_BASE      0x0ae94000
#define K60_CTL_TOP       0x16014
#define K60_CTL_START     0x1601c
#define K60_CTL_ACTIVE    0x160f4
#define K60_INTF_FRAMES   0x360ac
#define K60_INTF_MUX      0x3625c
#define K60_INTF_STATUS   0x3626c
#define K60_TEAR_ENABLE   0x36284
#define K60_AUTOREFRESH   0x362b4
#define K60_IRQ_ENABLE    0x01010
#define K60_IRQ_STATUS    0x01014
#define K60_IRQ_CLEAR     0x01018
#define K60_PP_DONE       BIT(8)
#define K60_UNDERRUN      BIT(26)
#define K60_DSI_VERSION   0x000
#define K60_DSI_CTRL      0x004
#define K60_DSI_STATUS    0x008
#define K60_DSI_DMA       0x03c
#define K60_DSI_LENGTH    0x04c
#define K60_DSI_TRIGGER   0x084
#define K60_DSI_KICK      0x090
#define K60_DSI_IRQ       0x110
#define K60_DSI_FIFO_CTL  0x15c
#define K60_DSI_FIFO_DATA 0x17c
#define K60_DSI_FIFO_RST  0x1ec
#define K60_DMA_DONE      BIT(0)
#define K60_DSI_IRQ_STATUS (BIT(0) | BIT(8) | BIT(10) | BIT(12) | BIT(14) | \
			    BIT(16) | BIT(20) | BIT(24) | BIT(28) | BIT(30))

struct k60_abl90 {
	void __iomem *dpu;
	void __iomem *dsi;
	struct mutex lock;
	u32 original_autorefresh;
	unsigned int target_hz;
	unsigned int panel_hz;
	u64 completed;
	u64 errors;
	bool panel_on;
	bool paused;
	bool faulted;
	bool continuous;
	bool sync60;
};

/* M11A 42 02 0A timing-switch batches from the stock Mondrian DT. */
static const u32 k60_switch_60[] = {
	0x0015022f, 0x0015008b, 0x40390006, 0x52aa55f0, 0xffff0008,
	0x0015036f, 0x001510c0, 0x0015316f, 0x001521df,
	0x40390006, 0x52aa55f0, 0xffff0208, 0x001530cc, 0x801501ce,
};
static const u32 k60_switch_90[] = {
	0x0015012f, 0x0015108b, 0x40390006, 0x52aa55f0, 0xffff0008,
	0x0015036f, 0x001510c0, 0x0015316f, 0x001520df,
	0x40390006, 0x52aa55f0, 0xffff0208, 0x001530cc, 0x801501ce,
};

static bool k60_splash_active(struct k60_abl90 *k60)
{
	const u32 source_offsets[] = {0x5014, 0x7014, 0x9014, 0xb014,
				      0x25014, 0x27014, 0x29014, 0x2b014};
	unsigned int i;

	if (readl(k60->dpu + K60_CTL_ACTIVE) != BIT(1) ||
	    !(readl(k60->dpu + K60_CTL_TOP) & BIT(17)) ||
	    (readl(k60->dpu + K60_INTF_MUX) & 0xf) ||
	    readl(k60->dpu + K60_TEAR_ENABLE) != 1)
		return false;
	for (i = 0; i < ARRAY_SIZE(source_offsets); i++)
		if (readl(k60->dpu + source_offsets[i]) == K60_FB_BASE)
			return true;
	return false;
}

static bool k60_dpu_idle(struct k60_abl90 *k60)
{
	return !readl(k60->dpu + K60_CTL_START) &&
	       !readl(k60->dpu + K60_INTF_STATUS);
}

static int k60_pause_autorefresh(struct k60_abl90 *k60)
{
	if (k60->paused)
		return 0;
	if (!k60_splash_active(k60))
		return -ENODEV;
	writel(k60->original_autorefresh & ~BIT(31), k60->dpu + K60_AUTOREFRESH);
	k60->paused = true;
	/* Let the last firmware-initiated scanout drain before using the FIFO. */
	usleep_range(33000, 35000);
	return k60_dpu_idle(k60) ? 0 : -EBUSY;
}

static void k60_resume_autorefresh(struct k60_abl90 *k60, bool continuous)
{
	u32 value = continuous ? BIT(31) | 1 : k60->original_autorefresh;

	if (!k60->paused && readl(k60->dpu + K60_AUTOREFRESH) == value)
		return;
	writel(value, k60->dpu + K60_AUTOREFRESH);
	k60->paused = false;
}

static int k60_dsi_send(struct k60_abl90 *k60, const u32 *words,
			unsigned int count, bool low_power)
{
	void __iomem *dsi = k60->dsi;
	u32 dma, trigger, length, irq, enables;
	unsigned int i;
	int ret;

	if (!k60_dpu_idle(k60) ||
	    readl(dsi + K60_DSI_VERSION) != 0x20060000 ||
	    (readl(dsi + K60_DSI_CTRL) & 0xf7) != 0xf5 ||
	    readl(dsi + K60_DSI_FIFO_CTL))
		return -EBUSY;
	ret = readl_poll_timeout(dsi + K60_DSI_STATUS, irq, !(irq & 0x1f), 200, 40000);
	if (ret)
		return ret;

	dma = readl(dsi + K60_DSI_DMA);
	trigger = readl(dsi + K60_DSI_TRIGGER);
	length = readl(dsi + K60_DSI_LENGTH);
	enables = readl(dsi + K60_DSI_IRQ) & ~K60_DSI_IRQ_STATUS;
	writel(enables | K60_DMA_DONE, dsi + K60_DSI_IRQ);
	writel(BIT(1) | BIT(2) | (3 << 16), dsi + K60_DSI_FIFO_CTL);
	for (i = 0; i < count; i++)
		writel(words[i], dsi + K60_DSI_FIFO_DATA);
	if (count & 1)
		writel(0, dsi + K60_DSI_FIFO_DATA);
	writel((dma & ~(BIT(31) | BIT(29) | BIT(26) | BIT(24))) |
	       BIT(28) | (low_power ? BIT(26) : 0), dsi + K60_DSI_DMA);
	writel(count * sizeof(u32), dsi + K60_DSI_LENGTH);
	writel((trigger & ~7) | 4, dsi + K60_DSI_TRIGGER);
	writel(1, dsi + K60_DSI_KICK);
	ret = readl_poll_timeout(dsi + K60_DSI_IRQ, irq, irq & K60_DMA_DONE, 100, 40000);
	if (readl(dsi + K60_DSI_STATUS) & BIT(1))
		return -EIO;

	writel(0, dsi + K60_DSI_FIFO_CTL);
	writel(1, dsi + K60_DSI_FIFO_RST);
	udelay(5);
	writel(0, dsi + K60_DSI_FIFO_RST);
	writel(length, dsi + K60_DSI_LENGTH);
	writel(dma, dsi + K60_DSI_DMA);
	writel(trigger, dsi + K60_DSI_TRIGGER);
	writel(enables | (irq & K60_DMA_DONE), dsi + K60_DSI_IRQ);
	return ret;
}

static int k60_set_panel_rate(struct k60_abl90 *k60, unsigned int hz)
{
	const u32 *words = hz == 90 ? k60_switch_90 : k60_switch_60;
	int ret;

	if (!k60->panel_on)
		return 0;
	if (k60->sync60) {
		if (!k60->faulted)
			return k60_pause_autorefresh(k60);
		k60_resume_autorefresh(k60, true);
		return 0;
	}
	if (hz != k60->panel_hz) {
		ret = k60_pause_autorefresh(k60);
		if (ret)
			return ret;
		ret = k60_dsi_send(k60, words, ARRAY_SIZE(k60_switch_60), false);
		if (ret)
			return ret;
		k60->panel_hz = hz;
		usleep_range(30000, 33000);
	}
	if (hz == 60 || k60->continuous)
		k60_resume_autorefresh(k60, hz == 90);
	return 0;
}

static int k60_present(struct k60_abl90 *k60)
{
	u32 before, irq;
	int ret;

	if (!k60->paused || !k60_dpu_idle(k60) ||
	    (readl(k60->dpu + K60_IRQ_ENABLE) & K60_PP_DONE) ||
	    (readl(k60->dpu + K60_IRQ_STATUS) & K60_UNDERRUN))
		return -EBUSY;
	before = readl(k60->dpu + K60_INTF_FRAMES);
	writel(K60_PP_DONE, k60->dpu + K60_IRQ_CLEAR);
	if (readl(k60->dpu + K60_IRQ_STATUS) & K60_PP_DONE)
		return -EIO;

	/* Publish the WC framebuffer stores before the display fetches pixels. */
	mb();
	writel(1, k60->dpu + K60_CTL_START);
	ret = readl_poll_timeout(k60->dpu + K60_IRQ_STATUS, irq,
				 irq & (K60_PP_DONE | K60_UNDERRUN), 150, 70000);
	if (ret || (irq & K60_UNDERRUN) || !k60_dpu_idle(k60) ||
	    readl(k60->dpu + K60_INTF_FRAMES) - before != 1)
		return ret ?: -EIO;
	k60->completed++;
	return 0;
}

static void k60_record_fault(struct simpledrm_device *sdev, int error)
{
	struct k60_abl90 *k60 = sdev->k60_abl;

	k60->errors++;
	if (!k60->faulted)
		drm_err(&sdev->sysfb.dev, "Mondrian ABL commit failed: %d\n", error);
	k60->faulted = true;
	if (k60_dpu_idle(k60))
		k60_set_panel_rate(k60, 60);
}

static void k60_atomic_commit_tail(struct drm_atomic_commit *state)
{
	struct drm_sysfb_device *sysfb = to_drm_sysfb_device(state->dev);
	struct simpledrm_device *sdev = container_of(sysfb, struct simpledrm_device, sysfb);
	struct k60_abl90 *k60 = sdev->k60_abl;
	struct drm_crtc_state *crtc = drm_atomic_get_new_crtc_state(state, &sdev->crtc);
	struct drm_plane_state *plane = drm_atomic_get_new_plane_state(state, &sdev->primary_plane);
	int ret = 0;

	mutex_lock(&k60->lock);
	drm_atomic_helper_commit_modeset_disables(state->dev, state);
	if (crtc) {
		k60->target_hz = crtc->active && drm_mode_vrefresh(&crtc->mode) == 90 ? 90 : 60;
		if (k60->target_hz == 60 || !k60->faulted)
			ret = k60_set_panel_rate(k60, k60->target_hz);
	}
	drm_atomic_helper_commit_planes(state->dev, state, 0);
	drm_atomic_helper_commit_modeset_enables(state->dev, state);
	if (!ret && !k60->continuous && k60->panel_on &&
	    (k60->sync60 || k60->panel_hz == 90) &&
	    !k60->faulted && plane && plane->visible)
		ret = k60_present(k60);
	if (ret)
		k60_record_fault(sdev, ret);
	/* simpledrm generates the event here, after the actual PP0 completion. */
	drm_atomic_helper_fake_vblank(state);
	mutex_unlock(&k60->lock);

	drm_atomic_helper_commit_hw_done(state);
	drm_atomic_helper_wait_for_vblanks(state->dev, state);
	drm_atomic_helper_cleanup_planes(state->dev, state);
}

static const struct drm_mode_config_helper_funcs k60_mode_config_helpers = {
	.atomic_commit_tail = k60_atomic_commit_tail,
};

static int k60_connector_get_modes(struct drm_connector *connector)
{
	struct drm_sysfb_device *sysfb = to_drm_sysfb_device(connector->dev);
	struct simpledrm_device *sdev = container_of(sysfb, struct simpledrm_device, sysfb);
	struct drm_display_mode *mode;
	int count = drm_sysfb_connector_helper_get_modes(connector);

	if (sdev->k60_abl->sync60)
		return count;

	mode = drm_mode_duplicate(connector->dev, &sysfb->fb_mode);
	if (!mode)
		return count;
	mode->clock = mode->clock * 3 / 2;
	mode->type = DRM_MODE_TYPE_DRIVER;
	drm_mode_probed_add(connector, mode);
	return count + 1;
}

static enum drm_mode_status k60_mode_valid(struct drm_device *dev,
					  const struct drm_display_mode *mode)
{
	struct drm_sysfb_device *sysfb = to_drm_sysfb_device(dev);
	struct simpledrm_device *sdev = container_of(sysfb, struct simpledrm_device, sysfb);
	struct drm_display_mode candidate = sysfb->fb_mode;

	if (drm_mode_equal(&candidate, mode))
		return MODE_OK;
	if (sdev->k60_abl->sync60)
		return MODE_BAD;
	candidate.clock = candidate.clock * 3 / 2;
	return drm_mode_equal(&candidate, mode) ? MODE_OK : MODE_BAD;
}

static enum drm_mode_status k60_connector_mode_valid(struct drm_connector *connector,
						    const struct drm_display_mode *mode)
{
	return k60_mode_valid(connector->dev, mode);
}

static enum drm_mode_status k60_crtc_mode_valid(struct drm_crtc *crtc,
					       const struct drm_display_mode *mode)
{
	return k60_mode_valid(crtc->dev, mode);
}

static const struct drm_crtc_helper_funcs k60_crtc_helpers = {
	.mode_valid = k60_crtc_mode_valid,
	.atomic_check = drm_sysfb_crtc_helper_atomic_check,
};

static const struct drm_connector_helper_funcs k60_connector_helpers = {
	.get_modes = k60_connector_get_modes,
	.mode_valid = k60_connector_mode_valid,
};

static ssize_t k60_abl_status_show(struct device *dev, struct device_attribute *attr,
				  char *buf)
{
	struct simpledrm_device *sdev = dev_get_drvdata(dev);
	struct k60_abl90 *k60 = sdev->k60_abl;
	ssize_t count;

	mutex_lock(&k60->lock);
	count = sysfs_emit(buf, "target=%u panel=%u on=%d paused=%d completed=%llu errors=%llu faulted=%d frames=%u afr=%#x underrun=%d sync60=%d\n",
			   k60->target_hz, k60->panel_hz, k60->panel_on, k60->paused,
			   k60->completed, k60->errors, k60->faulted,
			   readl(k60->dpu + K60_INTF_FRAMES),
			   readl(k60->dpu + K60_AUTOREFRESH),
			   !!(readl(k60->dpu + K60_IRQ_STATUS) & K60_UNDERRUN),
			   k60->sync60);
	mutex_unlock(&k60->lock);
	return count;
}
static DEVICE_ATTR_RO(k60_abl_status);

static ssize_t k60_abl_power_show(struct device *dev, struct device_attribute *attr,
				 char *buf)
{
	struct simpledrm_device *sdev = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%s\n", READ_ONCE(sdev->k60_abl->panel_on) ? "on" : "off");
}

static ssize_t k60_abl_power_store(struct device *dev, struct device_attribute *attr,
				  const char *buf, size_t count)
{
	struct simpledrm_device *sdev = dev_get_drvdata(dev);
	struct k60_abl90 *k60 = sdev->k60_abl;
	u32 word;
	bool on;
	int ret = 0;

	if (sysfs_streq(buf, "on"))
		on = true;
	else if (sysfs_streq(buf, "off"))
		on = false;
	else
		return -EINVAL;
	word = 0x80050000 | (on ? 0x29 : 0x28);

	mutex_lock(&k60->lock);
	if (on == k60->panel_on)
		goto out;
	ret = k60_pause_autorefresh(k60);
	if (!ret)
		ret = k60_dsi_send(k60, &word, 1, true);
	if (ret)
		goto out;
	k60->panel_on = on;
	if (on) {
		usleep_range(30000, 33000);
		ret = k60_set_panel_rate(k60, k60->faulted ? 60 : k60->target_hz);
		if (!ret && !k60->faulted && !k60->continuous &&
		    (k60->sync60 || k60->panel_hz == 90))
			ret = k60_present(k60);
	}
out:
	if (ret)
		k60_record_fault(sdev, ret);
	mutex_unlock(&k60->lock);
	return ret ?: count;
}
static DEVICE_ATTR_RW(k60_abl_power);

static struct attribute *k60_abl_attrs[] = {
	&dev_attr_k60_abl_status.attr,
	&dev_attr_k60_abl_power.attr,
	NULL,
};
static const struct attribute_group k60_abl_group = {
	.attrs = k60_abl_attrs,
};

static int k60_abl_init(struct simpledrm_device *sdev, struct platform_device *pdev,
			struct resource *mem)
{
	struct device *dev = &pdev->dev;
	struct k60_abl90 *k60;
	bool sync60 = of_property_read_bool(dev->of_node, "xiaomi,abl-sync60-test");
	int ret;

	if (!of_machine_is_compatible("xiaomi,mondrian") ||
	    (!sync60 && !of_property_read_bool(dev->of_node, "xiaomi,abl-90hz-test")))
		return 0;
	if (!mem || mem->start != K60_FB_BASE || sdev->sysfb.fb_pitch != 5760 ||
	    sdev->sysfb.fb_mode.hdisplay != 1440 || sdev->sysfb.fb_mode.vdisplay != 3200)
		return -EINVAL;

	k60 = devm_kzalloc(dev, sizeof(*k60), GFP_KERNEL);
	if (!k60)
		return -ENOMEM;
	k60->dpu = devm_ioremap(dev, K60_DPU_BASE, 0x40000);
	k60->dsi = devm_ioremap(dev, K60_DSI_BASE, 0x1000);
	if (!k60->dpu || !k60->dsi)
		return -ENOMEM;
	k60->original_autorefresh = readl(k60->dpu + K60_AUTOREFRESH);
	if (!k60_splash_active(k60) || k60->original_autorefresh != (BIT(31) | 60) ||
	    readl(k60->dsi + K60_DSI_VERSION) != 0x20060000) {
		dev_warn(dev, "Mondrian ABL handoff guard rejected experimental commit mode\n");
		return 0;
	}

	mutex_init(&k60->lock);
	k60->panel_on = true;
	k60->target_hz = 60;
	k60->sync60 = sync60;
	k60->continuous = !sync60 &&
			  of_property_read_bool(dev->of_node, "xiaomi,abl-autorefresh-test");
	k60->panel_hz = 60;
	sdev->k60_abl = k60;
	ret = devm_device_add_group(dev, &k60_abl_group);
	if (ret)
		sdev->k60_abl = NULL;
	return ret;
}
