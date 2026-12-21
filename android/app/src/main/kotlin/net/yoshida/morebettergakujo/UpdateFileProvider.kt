package net.yoshida.morebettergakujo

import androidx.core.content.FileProvider

/** Own subclass so the manifest merger cannot clash with another library's FileProvider. */
class UpdateFileProvider : FileProvider()
