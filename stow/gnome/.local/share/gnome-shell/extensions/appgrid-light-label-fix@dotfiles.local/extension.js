import Gio from 'gi://Gio';
import St from 'gi://St';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

export default class AppGridLightLabelFixExtension extends Extension {
    enable() {
        this._stylesheet = Gio.File.new_for_path(`${this.path}/stylesheet.css`);
        const theme = St.ThemeContext.get_for_stage(global.stage).get_theme();
        theme.load_stylesheet(this._stylesheet);
    }

    disable() {
        if (this._stylesheet) {
            const theme = St.ThemeContext.get_for_stage(global.stage).get_theme();
            theme.unload_stylesheet(this._stylesheet);
            this._stylesheet = null;
        }
    }
}
